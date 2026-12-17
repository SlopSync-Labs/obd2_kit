import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' as fbp;

import 'obd_adapter_filter.dart';
import 'obd_adapter_profile.dart';
import 'obd_battery.dart';
import 'obd_control.dart';
import 'obd_device.dart';
import 'obd_dtc.dart';
import 'obd_freeze_frame.dart';
import 'obd_isotp.dart';
import 'obd_mode.dart';
import 'obd_o2_monitor.dart';
import 'obd_pid.dart';
import 'obd_retry.dart';
import 'obd_test_results.dart';
import 'obd_vehicle_check.dart';

enum ObdConnectionState { disconnected, connecting, connected, error }

/// The step of [Obd2Client.connect] that failed.
enum ObdConnectStage {
  /// The BLE link to the adapter could not be made.
  link,

  /// The BLE link was made, but the ELM327 set-up ([Obd2Client.openSession])
  /// failed.
  setup,
}

/// [Obd2Client.connect] failed on every try. [stage] says which step failed on
/// the last try, so the app can choose its message.
class ObdConnectError implements Exception {
  const ObdConnectError(this.stage, this.cause, {required this.attempts});

  final ObdConnectStage stage;

  /// The error thrown by the failed step on the last try.
  final Object cause;

  /// How many tries were made.
  final int attempts;

  @override
  String toString() =>
      'ObdConnectError: ${stage.name} failed after $attempts attempt(s): $cause';
}

/// The BLE and adapter steps of [Obd2Client.connect]. Set on a client only by
/// tests, to run the retry loop without a BLE device.
@visibleForTesting
class ObdConnectSteps {
  const ObdConnectSteps({
    required this.link,
    required this.setUp,
    required this.clear,
  });

  /// Makes the BLE link.
  final Future<void> Function(ObdDevice device) link;

  /// Runs the ELM327 set-up over the link.
  final Future<void> Function(ObdDevice device, Duration timeout) setUp;

  /// Drops the BLE link of a failed try, so a half-open link is not reused.
  final Future<void> Function(ObdDevice device) clear;
}

/// The adapter did not answer a command within its time limit.
class ObdTimeout implements Exception {
  const ObdTimeout(this.command, this.limit);

  /// The command line that got no answer, for example `0902`.
  final String command;
  final Duration limit;

  @override
  String toString() =>
      'ObdTimeout: no reply to $command within ${limit.inMilliseconds} ms';
}

/// One command sent to the adapter and the raw text that came back for it.
///
/// Emitted on [Obd2Client.exchanges] for every command, including the AT
/// init commands. Useful for showing exactly what the adapter said.
class ObdExchange {
  const ObdExchange(this.command, this.response, {this.timedOut = false});

  /// The command line sent, for example `010C`.
  final String command;

  /// The raw text received up to the ELM327 `>` prompt, unmodified. On a
  /// timeout this is whatever partial text arrived before the timer expired
  /// (possibly empty).
  final String response;

  /// True if no prompt arrived in time and [response] is partial.
  final bool timedOut;

  @override
  String toString() => 'ObdExchange($command, timedOut: $timedOut): $response';
}

/// Thin wrapper over flutter_blue_plus so callers deal only in [ObdDevice].
class Obd2Client {
  StreamSubscription<List<fbp.ScanResult>>? _scanSub;
  fbp.BluetoothDevice? _device;

  // Cached ELM327 session (write/notify characteristics + the AT init
  // sequence already run) for the currently connected device. Rebuilding
  // this — and re-running the full ATWS/ATE0/ATL0/ATSP0 reset — on every
  // single read call is slow and, on real BLE clones, unreliable if calls
  // happen back-to-back (e.g. a user running several individual PID reads
  // one after another from the tester app). Instead it's established once
  // per connection and reused until [disconnect] tears it down.
  fbp.BluetoothDevice? _sessionDevice;
  Future<String> Function(String cmd, {Duration? timeout})? _sendCommand;
  StreamSubscription<List<int>>? _notifySub;
  StreamController<String>? _responseController;
  Duration _commandTimeout = const Duration(seconds: 15);

  // Set by a test (see attachTestSession) instead of a real BLE device.
  bool _testSession = false;

  // The ATH/ATS modes the caller last set through sendRaw. readVin restores
  // these after it changes the modes for its own read. Defaults match a fresh
  // ELM327 session: headers off, spaces on.
  bool _headersOn = false;
  bool _spacesOn = true;

  // Serializes whole operations (a readVin sequence, a sendRaw plus its mode
  // tracking) so another caller cannot see the temporary modes in between.
  Future<void> _opChain = Future.value();

  // Serializes command execution so two callers can never have overlapping
  // sends in flight on the same session (e.g. a background watchPid poll and
  // a manual read triggered at the same time) — each waits for the previous
  // command's response before writing its own, since the ELM327's
  // request/response model has no way to disambiguate interleaved replies.
  Future<void> _lock = Future.value();

  final _connectionStateController =
      StreamController<ObdConnectionState>.broadcast();
  Stream<ObdConnectionState> get connectionState =>
      _connectionStateController.stream;

  final _exchangeController = StreamController<ObdExchange>.broadcast();

  /// Every command sent to the adapter and its raw reply, in order. Events are
  /// emitted as commands complete, so a listener can collect the exchanges
  /// made by one operation. Nothing is sent or re-run to produce these.
  Stream<ObdExchange> get exchanges => _exchangeController.stream;

  /// Scans for BLE devices. With [onlyObd] (the default), only devices that
  /// look like ELM327-style OBD-II adapters are listed: by advertised name
  /// (see [looksLikeObdAdapter]) or by an advertised OBD serial service.
  /// Pass `onlyObd: false` to list every device, for adapters the filter
  /// does not recognise. Unnamed devices are listed by their address.
  Stream<ObdDevice> scan({
    Duration timeout = const Duration(seconds: 10),
    bool onlyObd = true,
  }) {
    final controller = StreamController<ObdDevice>.broadcast();
    final seenIds = <String>{};
    Timer? timeoutTimer;

    controller.onListen = () async {
      _scanSub = fbp.FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
          final name = result.device.platformName.isNotEmpty
              ? result.device.platformName
              : result.advertisementData.advName;
          final services =
              result.advertisementData.serviceUuids.map((g) => g.str).toList();
          if (onlyObd && !looksLikeObdAdapter(name, serviceUuids: services)) {
            continue;
          }
          if (seenIds.add(result.device.remoteId.str)) {
            controller.add(ObdDevice(
              id: result.device.remoteId.str,
              platformName: name.isNotEmpty
                  ? name
                  : 'Unnamed device (${result.device.remoteId.str})',
            ));
          }
        }
      });

      // Always stop the scan and close the stream after [timeout], even if
      // startScan below throws — otherwise a failed scan start (e.g. a
      // previous scan not yet fully stopped) leaves the stream open forever
      // and callers see scanning as permanently "stuck".
      timeoutTimer = Timer(timeout, () async {
        await stopScan();
        if (!controller.isClosed) await controller.close();
      });

      try {
        await fbp.FlutterBluePlus.startScan(timeout: timeout);
      } catch (e, st) {
        timeoutTimer?.cancel();
        if (!controller.isClosed) {
          controller.addError(e, st);
          await stopScan();
          await controller.close();
        }
      }
    };

    controller.onCancel = () {
      timeoutTimer?.cancel();
      return stopScan();
    };

    return controller.stream;
  }

  Future<void> stopScan() async {
    await fbp.FlutterBluePlus.stopScan();
    await _scanSub?.cancel();
    _scanSub = null;
  }

  /// Connects to the adapter and runs the ELM327 init ([openSession]) as one
  /// try. A failed try drops the BLE link, so a half-open link is not reused,
  /// then waits [retryDelay] times the failed try number before the next try.
  /// Up to [attempts] tries are made.
  ///
  /// [onAttempt] is called with each try number, starting at 1. After the last
  /// failed try this throws [ObdConnectError], whose stage names the step that
  /// failed.
  Future<void> connect(
    ObdDevice device, {
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    assert(attempts >= 1);
    final steps = connectStepsForTest ?? _defaultConnectSteps;
    _connectionStateController.add(ObdConnectionState.connecting);
    var stage = ObdConnectStage.link;
    for (var n = 1;; n++) {
      onAttempt?.call(n);
      try {
        stage = ObdConnectStage.link;
        await steps.link(device);
        stage = ObdConnectStage.setup;
        await steps.setUp(device, timeout);
        _device = fbp.BluetoothDevice.fromId(device.id);
        _connectionStateController.add(ObdConnectionState.connected);
        return;
      } catch (e) {
        await _clearHalfOpenLink(device, steps.clear);
        if (n >= attempts) {
          _connectionStateController.add(ObdConnectionState.error);
          throw ObdConnectError(stage, e, attempts: n);
        }
        await Future.delayed(retryPause(retryDelay, n));
      }
    }
  }

  /// Set by a test to replace the BLE and set-up steps of [connect].
  @visibleForTesting
  ObdConnectSteps? connectStepsForTest;

  ObdConnectSteps get _defaultConnectSteps => ObdConnectSteps(
        link: (device) => fbp.BluetoothDevice.fromId(device.id).connect(),
        setUp: (device, timeout) =>
            openSession(deviceId: device.id, timeout: timeout),
        clear: (device) => fbp.BluetoothDevice.fromId(device.id).disconnect(),
      );

  /// Drops the state of a failed [connect] try. Best effort: a failed
  /// disconnect must not hide the connect error.
  Future<void> _clearHalfOpenLink(
    ObdDevice device,
    Future<void> Function(ObdDevice device) clear,
  ) async {
    await _closeSession();
    _device = null;
    try {
      await clear(device);
    } catch (_) {
      // Best effort, see above.
    }
  }

  Future<void> disconnect() async {
    await _closeSession();
    await _device?.disconnect();
    _device = null;
    _connectionStateController.add(ObdConnectionState.disconnected);
  }

  Future<void> _closeSession() async {
    await _notifySub?.cancel();
    _notifySub = null;
    await _responseController?.close();
    _responseController = null;
    _sendCommand = null;
    _sessionDevice = null;
    _testSession = false;
    _resetProfileState();
  }

  // What captureProfile reports about the open session. Filled in as the
  // session opens and as commands go through [_observed]; cleared with it.
  BleLayout? _layout;
  final Map<String, String?> _setUpReplies = {};
  FirstRequest? _firstRequest;
  bool _firstRequestDone = false;

  void _resetProfileState() {
    _layout = null;
    _setUpReplies.clear();
    _firstRequest = null;
    _firstRequestDone = false;
  }

  /// Whether the given device id currently has a live BLE connection, per
  /// flutter_blue_plus's own global connection-state tracking (works even
  /// across separate [Obd2Client] instances).
  static bool isDeviceConnected(String deviceId) {
    return fbp.BluetoothDevice.fromId(deviceId).isConnected;
  }

  /// Live connected/disconnected state for the given device id, seeded with
  /// the current state. Works across separate [Obd2Client] instances since
  /// it reads flutter_blue_plus's own global tracking.
  static Stream<bool> deviceConnectedStream(String deviceId) {
    return fbp.BluetoothDevice.fromId(deviceId)
        .connectionState
        .map((state) => state == fbp.BluetoothConnectionState.connected);
  }

  /// Runs the ELM327 init now, instead of on the first read. Call it right
  /// after [connect] so a failed init shows up at connect time, not on the
  /// first request. Does nothing if the session is already open.
  Future<void> openSession({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
  }) {
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (_) async {},
    );
  }

  /// Sends one raw ELM327 command line (for example `010C` or `ATRV`) and
  /// returns the adapter's reply text up to the `>` prompt, without parsing.
  ///
  /// [timeout] is per command. The session's init uses a longer limit, so a
  /// slow first command does not fail the connection. Throws [ObdTimeout] if
  /// the adapter does not answer in time.
  ///
  /// The client remembers the ATH and ATS modes set here, so [readVin] can
  /// restore them after its own read. The reply is returned unchanged.
  Future<String> sendRaw(
    String cmd, {
    String? deviceId,
    Duration timeout = const Duration(seconds: 3),
  }) {
    return _withElmSession(
      deviceId: deviceId,
      timeout: const Duration(seconds: 15),
      action: (send) async {
        try {
          final reply = await send(cmd, timeout: timeout);
          _trackMode(cmd, reply);
          return reply;
        } on TimeoutException {
          throw ObdTimeout(cmd, timeout);
        }
      },
    );
  }

  /// Reads the adapter's battery voltage (`ATRV`) in volts, for example 12.6.
  ///
  /// Sends `ATRV` through [sendRaw]; no vehicle request is made. Returns null
  /// when the reply cannot be parsed (`?`, `NO DATA`, empty) or the adapter
  /// does not answer within [timeout]. It does not throw for those cases.
  ///
  /// A null result does not say whether the battery is low. A low voltage with
  /// the engine off usually means a weak battery or the ignition is off; that
  /// judgement is left to the app. Connection errors are still thrown.
  Future<double?> readBatteryVoltage({
    String? deviceId,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final String reply;
    try {
      reply = await sendRaw('ATRV', deviceId: deviceId, timeout: timeout);
    } on ObdTimeout {
      return null;
    }
    return parseBatteryVoltage(reply);
  }

  /// Reads the vehicle's VIN over the connected OBD-II adapter, using the
  /// standard ELM327 init and a Mode 09 PID 02 (VIN) request.
  ///
  /// Returns the 17-character VIN, or null if the reply cannot be parsed or is
  /// ambiguous (several modules report different VINs). The raw adapter text
  /// is emitted on [exchanges].
  ///
  /// The result does not depend on how the caller configured the adapter: the
  /// read sets headers on (`ATH1`) and spaces on (`ATS1`). Afterwards the
  /// modes the caller last set through [sendRaw] are restored (best effort).
  ///
  /// A try is retried, up to [attempts] tries, when the reply is
  /// `UNABLE TO CONNECT` or has no parseable VIN. The first request after
  /// init often gets `UNABLE TO CONNECT` while the adapter searches for the
  /// protocol (ATSP0). The pause before try n+1 is [retryDelay] times n.
  /// [onAttempt] is called with each try number, starting at 1. A timeout is
  /// not retried.
  Future<String?> readVin({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) {
    assert(attempts >= 1);
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        try {
          // Headers on so each module's frames carry its CAN ID and ISO-TP
          // framing. Spaces on so the reply can be split into bytes.
          await send('ATH1');
          await send('ATS1');
          for (var n = 1;; n++) {
            onAttempt?.call(n);
            final response = await send('0902');
            final vin = response.contains('UNABLE TO CONNECT')
                ? null
                : parseVinResponse(response);
            if (vin != null) return vin;
            if (n >= attempts) return null;
            await Future.delayed(retryPause(retryDelay, n));
          }
        } finally {
          await _restoreModes(send);
        }
      },
    );
  }

  /// Reads the stored (confirmed) diagnostic trouble codes, Mode 03.
  ///
  /// Returns the codes from every module that answers, each code once. An
  /// empty list means no module reported a code (`NO DATA`, or only `00 00`
  /// padding). Throws [StateError] if the adapter rejects the command or the
  /// vehicle is not reached after [attempts] tries; see [_readDtcMode].
  Future<List<Dtc>> readStoredDtcs({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) {
    return _readDtcMode(
      '03',
      responseMode: 0x43,
      deviceId: deviceId,
      timeout: timeout,
      attempts: attempts,
      retryDelay: retryDelay,
      onAttempt: onAttempt,
    );
  }

  /// Reads the pending diagnostic trouble codes, Mode 07: faults seen on the
  /// last drive cycle that are not yet confirmed. Same result and errors as
  /// [readStoredDtcs].
  Future<List<Dtc>> readPendingDtcs({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) {
    return _readDtcMode(
      '07',
      responseMode: 0x47,
      deviceId: deviceId,
      timeout: timeout,
      attempts: attempts,
      retryDelay: retryDelay,
      onAttempt: onAttempt,
    );
  }

  /// Reads the on-board monitoring test results for [mid], Mode 06. These are
  /// the results of tests that are not monitored continuously, such as a
  /// catalyst or EVAP test. Each [TestResult] has the raw value and its limits.
  /// Pass/fail is decided from those raw values (see [TestResult.passed]).
  ///
  /// Returns one list of results per module that answers, flattened. Empty
  /// when there is no data (`NO DATA`). Values are not scaled into units: the
  /// scaling depends on the component (see ISO 15031-5), so the caller applies
  /// it.
  ///
  /// Throws [RangeError] for a MID outside 0-255. Retries and errors work as
  /// in [readStoredDtcs]. Applies to CAN vehicles; legacy protocols do not
  /// define Mode 06, so they usually return an empty list.
  Future<List<TestResult>> readTestResults({
    required int mid,
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) async {
    RangeError.checkValueInInterval(mid, 0, 0xFF, 'mid');
    assert(attempts >= 1);
    final cmd = '06${mid.toRadixString(16).padLeft(2, '0').toUpperCase()}';
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        final replies = await _requestMode(
          send,
          cmd,
          responseMode: 0x46,
          attempts: attempts,
          retryDelay: retryDelay,
          onAttempt: onAttempt,
        );
        return testResultsFromReplies(replies, mid: mid);
      },
    );
  }

  /// Asks the vehicle to run a control test or change a component's state,
  /// Mode 08 (bidirectional control). Examples are switching a solenoid on for
  /// a test, or running an EVAP test. Which [tid] and [data] are valid depends
  /// on the vehicle.
  ///
  /// **This changes the vehicle.** The component may move or switch while the
  /// request is active, and some controls need the engine off or in park.
  /// Never use this for reading. Pass [allowDangerous] as `true` to run it;
  /// otherwise this throws [ArgumentError] before anything is sent.
  ///
  /// Returns one [ComponentControlResult] per module that answers. Empty when
  /// there is no reply (`NO DATA`). Retries and errors work as in
  /// [readStoredDtcs]. Checked against fake replies only; not run on a vehicle.
  Future<List<ComponentControlResult>> controlComponent({
    required int tid,
    List<int> data = const [],
    required bool allowDangerous,
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) async {
    if (!allowDangerous) {
      throw ArgumentError.value(
        allowDangerous,
        'allowDangerous',
        'Mode 08 changes the vehicle. Pass allowDangerous: true to run it.',
      );
    }
    RangeError.checkValueInInterval(tid, 0, 0xFF, 'tid');
    for (final b in data) {
      RangeError.checkValueInInterval(b, 0, 0xFF, 'data');
    }
    assert(attempts >= 1);
    String hex(int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase();
    final cmd = '08${hex(tid)}${data.map(hex).join()}';
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        final replies = await _requestMode(
          send,
          cmd,
          responseMode: 0x48,
          attempts: attempts,
          retryDelay: retryDelay,
          onAttempt: onAttempt,
        );
        return [
          for (final reply in replies)
            if (reply.bytes.length >= 2 && reply.bytes[1] == tid)
              ComponentControlResult(
                canId: reply.canId,
                tid: tid,
                bytes: reply.bytes.sublist(2),
              ),
        ];
      },
    );
  }

  /// Reads the oxygen sensor monitoring test results for [tid], Mode 05.
  /// This is the pre-CAN form of the test results. CAN vehicles report the
  /// same data in Mode 06 ([readTestResults]), so they usually return an
  /// empty list here.
  ///
  /// One [O2MonitorResult] per module that answers. Its [O2MonitorResult.bytes]
  /// are the reply data after the `45 <tid>` header. They are not decoded:
  /// the sensor and value layout and the scaling depend on the test ID, and
  /// are left to the caller. Only the raw values are returned. Returns an
  /// empty list when there is no data (`NO DATA`).
  ///
  /// Throws [RangeError] for a TID outside 0-255. Retries and errors work as
  /// in [readStoredDtcs]. Applies to legacy (non-CAN) protocols.
  Future<List<O2MonitorResult>> readO2MonitorResults({
    required int tid,
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) async {
    RangeError.checkValueInInterval(tid, 0, 0xFF, 'tid');
    assert(attempts >= 1);
    final cmd = '05${tid.toRadixString(16).padLeft(2, '0').toUpperCase()}';
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        final replies = await _requestMode(
          send,
          cmd,
          responseMode: 0x45,
          attempts: attempts,
          retryDelay: retryDelay,
          onAttempt: onAttempt,
        );
        return [
          for (final reply in replies)
            if (reply.bytes.length >= 2 && reply.bytes[1] == tid)
              O2MonitorResult(canId: reply.canId, tid: tid, bytes: reply.bytes.sublist(2)),
        ];
      },
    );
  }

  /// Reads one PID's freeze frame data, Mode 02: the values captured when the
  /// stored fault was set. [frame] is `0` for the first stored fault.
  ///
  /// Returns null if the vehicle has no freeze frame stored (`NO DATA`) or
  /// does not return [pid] for that frame. Otherwise returns a [FreezeFrame]
  /// with the raw data bytes, and the decoded value when [pid] is in the
  /// Mode 01 registry. When several modules answer, the first match is used.
  ///
  /// Throws [ArgumentError] for a PID or frame outside 0-255. Retries and
  /// errors work as in [readStoredDtcs]. Applies to CAN, KWP and legacy
  /// protocols; CAN is the protocol this has been checked against in tests.
  Future<FreezeFrame?> readFreezeFrame({
    required int pid,
    int frame = 0,
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) async {
    RangeError.checkValueInInterval(pid, 0, 0xFF, 'pid');
    RangeError.checkValueInInterval(frame, 0, 0xFF, 'frame');
    assert(attempts >= 1);
    String hex(int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase();
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        final replies = await _requestMode(
          send,
          '02${hex(pid)}${hex(frame)}',
          responseMode: 0x42,
          attempts: attempts,
          retryDelay: retryDelay,
          onAttempt: onAttempt,
        );
        return freezeFrameFromReplies(replies, pid: pid, frame: frame);
      },
    );
  }

  /// Reads the diagnostic trouble code that caused the freeze frame (PID
  /// `0x02`, frame 0), or null if none is stored (`0000` or no freeze frame).
  Future<Dtc?> readFreezeFrameDtc({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) async {
    final frame = await readFreezeFrame(
      pid: 0x02,
      deviceId: deviceId,
      timeout: timeout,
      attempts: attempts,
      retryDelay: retryDelay,
      onAttempt: onAttempt,
    );
    if (frame == null) return null;
    return decodeDtcPairs(frame.data).firstOrNull;
  }

  /// Reads the permanent diagnostic trouble codes, Mode 0A. These codes are
  /// not erased by a clear (Mode 04), and the ECU removes them only after the
  /// fault has passed its self-test. Same result and errors as
  /// [readStoredDtcs].
  ///
  /// Mode 0A is in the CAN era of OBD-II (2010 and later in the US). Older
  /// vehicles and KWP cars do not answer it, so the result is an empty list.
  Future<List<Dtc>> readPermanentDtcs({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) {
    return _readDtcMode(
      '0A',
      responseMode: 0x4A,
      deviceId: deviceId,
      timeout: timeout,
      attempts: attempts,
      retryDelay: retryDelay,
      onAttempt: onAttempt,
    );
  }

  /// Clears the stored diagnostic trouble codes, the freeze frame data and the
  /// readiness monitor results on the vehicle, Mode 04.
  ///
  /// This changes the vehicle's diagnostic state. The codes come back if the
  /// faults are still present, and readiness monitors restart, so an emissions
  /// test may fail until they complete again. It is never run on a read path.
  /// Pass [confirm] as `true` to run it; anything else throws
  /// [ArgumentError] before any command is sent.
  ///
  /// Returns the number of modules that acknowledged the clear (`44` reply).
  /// Zero means no module answered: nothing was confirmed as cleared.
  ///
  /// A `UNABLE TO CONNECT` reply is retried, since the command never reached
  /// the vehicle. A timeout is not retried. Throws [StateError] if the adapter
  /// rejects the command (`?`). Applies to CAN, KWP and legacy protocols.
  Future<int> clearDtcs({
    String? deviceId,
    bool confirm = false,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) async {
    if (!confirm) {
      throw ArgumentError.value(
        confirm,
        'confirm',
        'Mode 04 clears trouble codes and freeze frame data on the vehicle. '
            'Pass confirm: true to run it.',
      );
    }
    assert(attempts >= 1);
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        final replies = await _requestMode(
          send,
          '04',
          responseMode: 0x44,
          attempts: attempts,
          retryDelay: retryDelay,
          onAttempt: onAttempt,
        );
        return replies.length;
      },
    );
  }

  /// Shared body of the DTC reads (Modes 03, 07, 0A). Runs one request with
  /// headers on and decodes the codes.
  ///
  /// Headers are switched on so CAN replies are split by module. A CAN reply
  /// has a DTC count byte after the mode byte (ISO 15765-4); KWP and
  /// headers-off replies do not. The count byte is not yet checked on a real
  /// CAN vehicle.
  Future<List<Dtc>> _readDtcMode(
    String cmd, {
    required int responseMode,
    required String? deviceId,
    required Duration timeout,
    required int attempts,
    required Duration retryDelay,
    OnAttempt? onAttempt,
  }) {
    assert(attempts >= 1);
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        final replies = await _requestMode(
          send,
          cmd,
          responseMode: responseMode,
          attempts: attempts,
          retryDelay: retryDelay,
          onAttempt: onAttempt,
        );
        return _dtcsFromReplies(replies);
      },
    );
  }

  /// Sends one mode request with headers on and returns the replies for the
  /// responding modules. Sets `ATH1` and `ATS1` for the request and restores
  /// the caller's modes afterwards (best effort), as [readVin] does.
  ///
  /// `UNABLE TO CONNECT` is retried, up to [attempts] tries, with the pause
  /// from [retryPause]. `NO DATA` is an answer, not an error, so it is not
  /// retried.
  Future<List<ModeReply>> _requestMode(
    Future<String> Function(String cmd, {Duration? timeout}) send,
    String cmd, {
    required int responseMode,
    required int attempts,
    required Duration retryDelay,
    OnAttempt? onAttempt,
  }) async {
    await send('ATH1');
    await send('ATS1');
    try {
      for (var n = 1;; n++) {
        onAttempt?.call(n);
        final response = await send(cmd);
        if (response.contains('?')) {
          throw StateError('Adapter rejected $cmd');
        }
        if (response.contains('UNABLE TO CONNECT')) {
          if (n >= attempts) {
            throw StateError(
              'Vehicle not reached for $cmd: UNABLE TO CONNECT after $n tries',
            );
          }
          await Future.delayed(retryPause(retryDelay, n));
          continue;
        }
        return parseModeReplies(response, responseMode);
      }
    } finally {
      await _restoreModes(send);
    }
  }

  /// Decodes the DTCs in Mode 03 (or 07, 0A) replies, merging modules and
  /// dropping repeats. A CAN reply (has a CAN ID) has a count byte after the
  /// mode byte; KWP and headers-off replies do not.
  List<Dtc> _dtcsFromReplies(List<ModeReply> replies) {
    final codes = <Dtc>{};
    for (final reply in replies) {
      final start = reply.canId != null ? 2 : 1;
      if (reply.bytes.length <= start) continue;
      codes.addAll(decodeDtcPairs(reply.bytes.sublist(start)));
    }
    return codes.toList();
  }

  /// Checks whether a vehicle answers through the adapter, and which protocol
  /// the adapter settled on.
  ///
  /// Sends `0100` first and `ATDPN` second. The protocol is only settled after
  /// a request has gone out, so `ATDPN` sent first reports `A0` (auto). The
  /// `0100` reply is classified by [classifyVehicleReply]. [timeout] applies
  /// to `0100`, which can take several seconds while the adapter searches.
  ///
  /// Does not throw for "no vehicle": that gives [VehicleState.adapterOnly].
  /// A timeout gives [VehicleState.unknown], and the protocol is null, because
  /// the adapter may still send its late reply and that reply would be read as
  /// the answer to `ATDPN`. A dropped link throws.
  ///
  /// While the state is [VehicleState.adapterOnly], `0100` is sent again, up
  /// to [attempts] times, with a pause of [retryDelay] times the failed try
  /// number. The adapter often needs a few tries to find the protocol after
  /// connect. A timeout is not retried. `ATDPN` is sent once, after the last
  /// `0100`. [onAttempt] is called with each try number, starting at 1.
  Future<VehicleCheck> checkVehicle({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
    int attempts = defaultAttempts,
    Duration retryDelay = defaultRetryDelay,
    OnAttempt? onAttempt,
  }) {
    assert(attempts >= 1);
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (send) async {
        var n = 1;
        VehicleState state;
        while (true) {
          onAttempt?.call(n);
          final String reply;
          try {
            reply = await send('0100', timeout: timeout);
          } on TimeoutException {
            return const VehicleCheck(VehicleState.unknown);
          }
          state = classifyVehicleReply(reply);
          if (state == VehicleState.vehicleOk || n >= attempts) break;
          await Future.delayed(retryPause(retryDelay, n));
          n++;
        }
        final String? protocol;
        try {
          protocol = protocolFromReply(
              await send('ATDPN', timeout: const Duration(seconds: 3)));
        } on TimeoutException {
          return VehicleCheck(state);
        }
        return VehicleCheck(state, protocol: protocol);
      },
    );
  }

  /// Attaches an in-memory adapter instead of a BLE device, for tests. Runs
  /// the same init as a real session. [send] answers each command line.
  @visibleForTesting
  Future<void> attachTestSession(
    Future<String> Function(String cmd, {Duration? timeout}) send,
  ) async {
    _resetProfileState();
    final observed = _observed(send);
    _sendCommand = observed;
    _testSession = true;
    await _runInit(observed);
  }

  /// Sets the BLE layout that [captureProfile] reports, for tests.
  @visibleForTesting
  void setBleLayoutForTest(BleLayout? layout) => _layout = layout;

  /// Wraps [send] so the set-up replies and the first `0100` are kept for
  /// [captureProfile]. The command goes out unchanged and its reply is
  /// returned unchanged.
  Future<String> Function(String cmd, {Duration? timeout}) _observed(
    Future<String> Function(String cmd, {Duration? timeout}) send,
  ) {
    return (cmd, {timeout}) => _observe(send, cmd, timeout: timeout);
  }

  static const _setUpCommands = {'ATWS', 'ATE0', 'ATL0', 'ATSP0'};

  Future<String> _observe(
    Future<String> Function(String cmd, {Duration? timeout}) send,
    String cmd, {
    Duration? timeout,
  }) async {
    final key = cmd.toUpperCase().replaceAll(' ', '');
    final isSetUp = _setUpCommands.contains(key);
    final isFirst = key == '0100' && !_firstRequestDone;
    if (!isSetUp && !isFirst) return send(cmd, timeout: timeout);

    final watch = Stopwatch()..start();
    try {
      final reply = await send(cmd, timeout: timeout);
      if (isSetUp) _setUpReplies[key] = cleanProfileReply(reply);
      if (isFirst) {
        final outcome = classifyVehicleReply(reply) == VehicleState.vehicleOk
            ? 'data'
            : (cleanProfileReply(reply) ?? 'no reply');
        _firstRequest = FirstRequest(
          outcome: outcome,
          elapsedMs: watch.elapsedMilliseconds,
        );
      }
      return reply;
    } on TimeoutException {
      if (isSetUp) _setUpReplies[key] = null;
      if (isFirst) {
        _firstRequest = FirstRequest(
          outcome: 'timeout',
          elapsedMs: watch.elapsedMilliseconds,
        );
      }
      rethrow;
    } finally {
      if (isFirst) _firstRequestDone = true;
    }
  }

  /// Describes the connected adapter: its BLE layout, what it reports about
  /// itself, which set-up commands it accepted, and the first `0100` result.
  ///
  /// Sends only read-only commands (`ATI`, `AT@1`, `ATRV`, `STDI`, `STI`). A
  /// command that is rejected, times out, or is not sent gives a null field,
  /// and the rest of the profile is still returned. Nothing is sent anywhere.
  /// The profile holds no VIN, no PID values, and no device ID.
  ///
  /// Call it after [connect] and [openSession]. The set-up replies and the
  /// first `0100` are the ones recorded while the session opened, so they
  /// describe the session that was actually run.
  Future<AdapterProfile> captureProfile({
    String? deviceId,
    Duration timeout = const Duration(seconds: 3),
  }) {
    return _withElmSession(
      deviceId: deviceId,
      timeout: const Duration(seconds: 15),
      action: (send) async {
        Future<String?> probe(String cmd) async {
          try {
            return identityValue(await send(cmd, timeout: timeout));
          } catch (_) {
            return null;
          }
        }

        final ati = await probe('ATI');
        final atAt1 = await probe('AT@1');
        final atrv = await probe('ATRV');
        final stdi = await probe('STDI');
        final sti = await probe('STI');
        return AdapterProfile(
          ble: _layout,
          ati: ati,
          atAt1: atAt1,
          atrv: atrv,
          stdi: stdi,
          sti: sti,
          setUp: Map.of(_setUpReplies),
          firstRequest: _firstRequest,
        );
      },
    );
  }

  /// Runs the ELM327 reset and sets the tracked modes to the session defaults.
  Future<void> _runInit(
    Future<String> Function(String cmd, {Duration? timeout}) send,
  ) async {
    // ATWS (warm start) rather than ATZ (full reset) — ATZ power-cycles the
    // ELM327 chip, which on many BLE clones drops the BLE connection itself
    // mid-init, causing every subsequent command to time out. This only
    // needs to run once per BLE connection, not before every command.
    for (final cmd in ['ATWS', 'ATE0', 'ATL0', 'ATSP0']) {
      await send(cmd);
    }
    _headersOn = false;
    _spacesOn = true;
  }

  /// Sets the modes back to what the caller last set through [sendRaw].
  Future<void> _restoreModes(
    Future<String> Function(String cmd, {Duration? timeout}) send,
  ) async {
    for (final cmd in [
      'ATH${_headersOn ? 1 : 0}',
      'ATS${_spacesOn ? 1 : 0}',
    ]) {
      try {
        await send(cmd);
      } catch (_) {
        // Best effort: a failed restore must not hide the VIN result.
      }
    }
  }

  /// Updates the tracked modes from a command the caller sent. A rejected
  /// command (`?`) changes nothing. ATH and ATS count only with an `OK` reply.
  /// The reset commands count whatever their reply text (ATZ replies with the
  /// version string, not `OK`), because they reset the adapter either way.
  void _trackMode(String cmd, String reply) {
    if (reply.contains('?')) return;
    final c = cmd.toUpperCase().replaceAll(' ', '');
    if (c == 'ATD' || c == 'ATZ' || c == 'ATWS') {
      _headersOn = false;
      _spacesOn = true;
      return;
    }
    if (!reply.contains('OK')) return;
    if (c == 'ATH0') _headersOn = false;
    if (c == 'ATH1') _headersOn = true;
    if (c == 'ATS0') _spacesOn = false;
    if (c == 'ATS1') _spacesOn = true;
  }

  /// Runs [op] after every operation queued before it has finished.
  Future<T> _runExclusive<T>(Future<T> Function() op) {
    final previous = _opChain;
    final done = Completer<void>();
    _opChain = done.future;
    return previous.then((_) async {
      try {
        return await op();
      } finally {
        done.complete();
      }
    });
  }

  /// True if any line looks like an ELM327 frame with headers on: a 3-digit
  /// CAN ID followed by a valid ISO-TP PCI byte (high nibble 0-3). The PCI
  /// check keeps a headers-off reply such as `014 49 02 01 ...` out of this path.
  bool _hasCanHeaders(String raw) => hasCanHeaders(raw);

  /// Extracts a VIN from a Mode 09 PID 02 payload (`49 02 <item>` then the
  /// ASCII characters, possibly padded with 00). Returns null if the payload
  /// isn't a VIN response or has fewer than 17 printable characters.
  String? _vinFromPayload(List<int> payload) {
    if (payload.length < 3 || payload[0] != 0x49 || payload[1] != 0x02) {
      return null;
    }
    final vin = String.fromCharCodes(
      payload.sublist(3).where((b) => b >= 0x20 && b <= 0x7e),
    );
    return vin.length >= 17 ? vin.substring(vin.length - 17) : null;
  }

  /// Reads the vehicle's odometer mileage (in kilometers) over the connected
  /// OBD-II adapter, using the standard ELM327 AT-command init sequence
  /// followed by a Mode 01 PID A6 (Odometer) request. Returns null if the
  /// response couldn't be parsed — note PID A6 is only supported by newer
  /// vehicles (SAE J1979-2 / WWH-OBD), so older vehicles will always return
  /// null here.
  Future<double?> readMileageKm({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
  }) {
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (sendCommand) async {
        final response = await sendCommand('01A6');
        return parseMileageResponse(response);
      },
    );
  }

  /// Reads the set of Mode 01 PIDs the vehicle's ECU supports, by querying
  /// PID 00 and then following its continuation bit (PID 0x20, 0x40, 0x60,
  /// ...) into further banks until either a bank reports no continuation or
  /// a bank's query fails to parse.
  Future<Set<int>> readSupportedPids({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
  }) {
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: _readSupportedPids,
    );
  }

  /// Reads every registered [mode01Pids] entry the ECU reports as supported
  /// (per [readSupportedPids]), in a single connection session.
  Future<List<ObdReading>> readAllSupportedData({
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
  }) {
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (sendCommand) async {
        final supported = await _readSupportedPids(sendCommand);
        final readings = <ObdReading>[];
        for (final def in mode01Pids.values) {
          if (!supported.contains(def.pid)) continue;
          final response = await sendCommand(
              '01${def.pid.toRadixString(16).padLeft(2, '0').toUpperCase()}');
          final reading = parsePidResponse(response, def);
          if (reading != null) readings.add(reading);
        }
        return readings;
      },
    );
  }

  /// Reads a single registered [mode01Pids] entry. Throws [ArgumentError]
  /// if [pid] has no registered decoder.
  Future<ObdReading?> readPid(
    int pid, {
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
  }) {
    final def = mode01Pids[pid];
    if (def == null) {
      throw ArgumentError(
          'No decoder registered for PID 0x${pid.toRadixString(16).toUpperCase()}');
    }
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (sendCommand) async {
        final response = await sendCommand(
            '01${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}');
        return parsePidResponse(response, def);
      },
    );
  }

  /// Reads a Mode 01 PID with no registered decoder, returning its raw data
  /// bytes (the bytes after the `41 <pid>` response header) — useful for
  /// identifying what an unregistered PID reports before adding a
  /// [PidDefinition] for it. Returns an empty list if the response couldn't
  /// be parsed (e.g. the PID isn't actually supported despite appearing in
  /// [readSupportedPids]'s bitmask).
  Future<List<int>> readPidRaw(
    int pid, {
    String? deviceId,
    Duration timeout = const Duration(seconds: 15),
  }) {
    return _withElmSession(
      deviceId: deviceId,
      timeout: timeout,
      action: (sendCommand) async {
        final response = await sendCommand(
            '01${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}');
        final hexBytes = _parseHexBytes(response);
        final headerIndex = findSupportedPidsHeader(hexBytes, pid);
        if (headerIndex == -1) return <int>[];
        return hexBytes.sublist(headerIndex + 2);
      },
    );
  }

  /// Polls a single registered [mode01Pids] entry on [interval], emitting a
  /// new [ObdReading] (or null if unparseable) each time it's read. There's
  /// no native push/subscribe mechanism in OBD-II/ELM327 — this is polling
  /// under the hood, exposed as a stream for convenience. Cancelling the
  /// subscription stops polling; if a poll fails (e.g. the adapter
  /// disconnects), the stream emits that error and closes rather than
  /// continuing to poll a dead connection. Throws [ArgumentError] if [pid]
  /// has no registered decoder.
  Stream<ObdReading?> watchPid(
    int pid, {
    String? deviceId,
    Duration interval = const Duration(seconds: 1),
    Duration timeout = const Duration(seconds: 15),
  }) {
    if (!mode01Pids.containsKey(pid)) {
      throw ArgumentError(
          'No decoder registered for PID 0x${pid.toRadixString(16).toUpperCase()}');
    }

    late StreamController<ObdReading?> controller;
    Timer? timer;

    Future<void> poll() async {
      try {
        final reading = await readPid(pid, deviceId: deviceId, timeout: timeout);
        if (!controller.isClosed) controller.add(reading);
      } catch (e, st) {
        timer?.cancel();
        if (!controller.isClosed) {
          controller.addError(e, st);
          await controller.close();
        }
      }
    }

    controller = StreamController<ObdReading?>.broadcast(
      onListen: () {
        poll();
        timer = Timer.periodic(interval, (_) => poll());
      },
      onCancel: () => timer?.cancel(),
    );
    return controller.stream;
  }

  Future<Set<int>> _readSupportedPids(
      Future<String> Function(String cmd, {Duration? timeout}) sendCommand) async {
    final supported = <int>{};
    var basePid = 0x00;
    while (true) {
      final cmd = '01${basePid.toRadixString(16).padLeft(2, '0').toUpperCase()}';
      // Retry a bank once before giving up on it — a single garbled/dropped
      // BLE notification can otherwise cut the walk short and silently
      // under-report supported PIDs on an otherwise-fine adapter.
      var bank = parseSupportedPidsResponse(await sendCommand(cmd), basePid);
      bank ??= parseSupportedPidsResponse(await sendCommand(cmd), basePid);
      if (bank == null) break;
      supported.addAll(bank);
      final nextBasePid = basePid + 0x20;
      if (!bank.contains(nextBasePid)) break;
      basePid = nextBasePid;
    }
    return supported;
  }

  /// Runs [action] against the ELM327 session for the given device,
  /// establishing that session (discovering characteristics, enabling
  /// notifications, and running the AT init sequence) on first use and
  /// reusing it for subsequent calls against the same device — rebuilding
  /// it, including the full adapter reset, on every call is slow and, on
  /// real BLE clones, unreliable when calls happen in quick succession.
  Future<T> _withElmSession<T>({
    required String? deviceId,
    required Duration timeout,
    required Future<T> Function(
      Future<String> Function(String cmd, {Duration? timeout}) sendCommand,
    ) action,
  }) {
    return _runExclusive(() async {
      if (_testSession && _sendCommand != null) {
        return action(_sendCommand!);
      }

      final bleDevice = _device ??
          (deviceId != null ? fbp.BluetoothDevice.fromId(deviceId) : null);
      if (bleDevice == null || !bleDevice.isConnected) {
        throw StateError('No connected OBD-II adapter');
      }

      if (_sendCommand == null || _sessionDevice?.remoteId != bleDevice.remoteId) {
        await _closeSession();
        await _openSession(bleDevice, timeout);
        _sessionDevice = bleDevice;
      }

      return action(_sendCommand!);
    });
  }

  Future<void> _openSession(fbp.BluetoothDevice bleDevice, Duration timeout) async {
    final services = await bleDevice.discoverServices();
    fbp.BluetoothCharacteristic? writeChar;
    fbp.BluetoothCharacteristic? notifyChar;

    // Prefer a single service that exposes both a write and a notify
    // characteristic — BLE UART bridges (used by virtually all ELM327 BLE
    // clones) group their TX/RX characteristics together in one custom
    // service, and picking mismatched characteristics from unrelated
    // services results in writes that silently never reach the adapter.
    for (final service in services) {
      fbp.BluetoothCharacteristic? serviceWriteChar;
      fbp.BluetoothCharacteristic? serviceNotifyChar;
      for (final c in service.characteristics) {
        if (c.properties.write || c.properties.writeWithoutResponse) {
          serviceWriteChar ??= c;
        }
        if (c.properties.notify || c.properties.indicate) {
          serviceNotifyChar ??= c;
        }
      }
      if (serviceWriteChar != null && serviceNotifyChar != null) {
        writeChar = serviceWriteChar;
        notifyChar = serviceNotifyChar;
        break;
      }
      writeChar ??= serviceWriteChar;
      notifyChar ??= serviceNotifyChar;
    }
    if (writeChar == null || notifyChar == null) {
      throw StateError('Adapter does not expose a usable serial characteristic');
    }
    final writeWithoutResponse =
        !writeChar.properties.write && writeChar.properties.writeWithoutResponse;
    _layout = _describeLayout(
      bleDevice,
      services,
      writeChar,
      notifyChar,
      writeWithoutResponse,
    );

    await notifyChar.setNotifyValue(true);
    // Give the adapter's BLE stack a moment to settle after enabling
    // notifications — some ELM327 BLE clones drop the very first write if
    // it lands immediately after the notify-enable handshake.
    await Future.delayed(const Duration(milliseconds: 300));
    final buffer = StringBuffer();
    final responseController = StreamController<String>.broadcast();
    final sub = notifyChar.lastValueStream.listen((bytes) {
      buffer.write(String.fromCharCodes(bytes));
      if (buffer.toString().contains('>')) {
        responseController.add(buffer.toString());
        buffer.clear();
      }
    });

    Future<String> sendCommandUnlocked(String cmd, Duration limit) async {
      final responseFuture = responseController.stream.first.timeout(limit);
      await writeChar!.write(
        '$cmd\r'.codeUnits,
        withoutResponse: writeWithoutResponse,
      );
      try {
        final response = await responseFuture;
        _exchangeController.add(ObdExchange(cmd, response));
        return response;
      } on TimeoutException {
        // Report whatever partial text arrived before dropping it, then drop
        // any late reply to this command, so it cannot be taken as the answer
        // to the next one.
        _exchangeController.add(
          ObdExchange(cmd, buffer.toString(), timedOut: true),
        );
        buffer.clear();
        rethrow;
      }
    }

    Future<String> sendCommand(String cmd, {Duration? timeout}) {
      final previous = _lock;
      final completer = Completer<void>();
      _lock = completer.future;
      return previous.then((_) async {
        try {
          return await sendCommandUnlocked(cmd, timeout ?? _commandTimeout);
        } finally {
          completer.complete();
        }
      });
    }

    _notifySub = sub;
    _responseController = responseController;
    final observed = _observed(sendCommand);
    _sendCommand = observed;
    _commandTimeout = timeout;

    await _runInit(observed);
  }

  /// Builds the BLE part of an adapter profile from the discovered GATT table
  /// and the characteristics the library chose. The device ID is not used:
  /// the advertised name is kept only if it is not the ID itself.
  BleLayout _describeLayout(
    fbp.BluetoothDevice bleDevice,
    List<fbp.BluetoothService> services,
    fbp.BluetoothCharacteristic writeChar,
    fbp.BluetoothCharacteristic notifyChar,
    bool writeWithoutResponse,
  ) {
    String? advName;
    var advServices = <String>[];
    for (final result in fbp.FlutterBluePlus.lastScanResults) {
      if (result.device.remoteId == bleDevice.remoteId) {
        advName = result.advertisementData.advName;
        advServices =
            result.advertisementData.serviceUuids.map((g) => g.str).toList();
        break;
      }
    }
    final name = (advName != null && advName.isNotEmpty)
        ? advName
        : bleDevice.platformName;
    final id = bleDevice.remoteId.str;

    int? mtu;
    try {
      mtu = bleDevice.mtuNow;
    } catch (_) {
      // Not reported on this platform or connection.
    }

    return BleLayout(
      platform: defaultTargetPlatform.name,
      advertisedName: (name.isEmpty || name == id) ? null : name,
      advertisedServices: advServices,
      services: [
        for (final s in services)
          GattServiceInfo(
            uuid: s.serviceUuid.str,
            characteristics: [
              for (final c in s.characteristics)
                GattCharacteristicInfo(
                  uuid: c.characteristicUuid.str,
                  properties: [
                    if (c.properties.read) 'read',
                    if (c.properties.write) 'write',
                    if (c.properties.writeWithoutResponse) 'writeWithoutResponse',
                    if (c.properties.notify) 'notify',
                    if (c.properties.indicate) 'indicate',
                  ],
                ),
            ],
          ),
      ],
      writeCharacteristic: writeChar.characteristicUuid.str,
      notifyCharacteristic: notifyChar.characteristicUuid.str,
      writeMode: writeWithoutResponse ? 'withoutResponse' : 'withResponse',
      mtu: mtu,
    );
  }

  /// Parses a (possibly multi-line) Mode 09 PID 02 response into a 17-char
  /// VIN. Strips the echoed command, prompt, and ISO-TP frame/PID headers,
  /// then converts the remaining hex byte pairs to ASCII.
  @visibleForTesting
  String? parseVinResponse(String raw) {
    if (_hasCanHeaders(raw)) {
      // Headers on (ATH1): reassemble each module's ISO-TP message. Modules
      // that report different VINs are ambiguous, so return null rather than
      // guess which one is right.
      final vins = <String>{};
      for (final message in reassembleIsoTp(raw)) {
        final vin = _vinFromPayload(message.payload);
        if (vin != null) vins.add(vin);
      }
      return vins.length == 1 ? vins.single : null;
    }

    // Headers off (ATH0): a multi-line reply repeats the 49 02 <frame no.> header on every line,
    // so strip it from each line rather than only the first. Lines without
    // the header are treated as continuation data.
    final vinBytes = <int>[];
    var sawHeader = false;
    for (final line in raw.split(RegExp(r'[\r\n]'))) {
      var lineBytes = _parseHexBytes(line);
      // KWP (ISO 9141 / ISO 14230) frames with headers on: 48 6B <addr>, then
      // the data, then a checksum byte. Strip the header and checksum.
      if (lineBytes.length >= 4 &&
          lineBytes[0] == 0x48 &&
          lineBytes[1] == 0x6B) {
        lineBytes = lineBytes.sublist(3, lineBytes.length - 1);
      }
      // Frame numbers run 01, 02, 03... so match any 49 02 <n> at line start.
      final hasHeader = lineBytes.length >= 3 &&
          lineBytes[0] == 0x49 &&
          lineBytes[1] == 0x02;
      if (hasHeader) {
        sawHeader = true;
        vinBytes.addAll(lineBytes.sublist(3));
      } else {
        vinBytes.addAll(lineBytes);
      }
    }
    if (!sawHeader) return null;
    // Padding bytes (00) and any stray control bytes are not printable ASCII.
    final vin = String.fromCharCodes(
      vinBytes.where((b) => b >= 0x20 && b <= 0x7e),
    );
    return vin.length >= 17 ? vin.substring(vin.length - 17) : null;
  }

  @visibleForTesting
  int findVinHeader(List<int> bytes) {
    for (var i = 0; i < bytes.length - 2; i++) {
      if (bytes[i] == 0x49 && bytes[i + 1] == 0x02 && bytes[i + 2] == 0x01) {
        return i;
      }
    }
    return -1;
  }

  /// Parses a Mode 01 PID A6 (Odometer) response into kilometers. The
  /// response header is `41 A6` followed by 4 data bytes forming a 32-bit
  /// big-endian value with a resolution of 0.1 km per SAE J1979-2. Returns
  /// null if the header or 4 data bytes aren't present.
  @visibleForTesting
  double? parseMileageResponse(String raw) {
    final hexBytes = _parseHexBytes(raw);
    final headerIndex = findMileageHeader(hexBytes);
    if (headerIndex == -1) return null;
    final dataStart = headerIndex + 2;
    if (dataStart + 4 > hexBytes.length) return null;
    final value = (hexBytes[dataStart] << 24) |
        (hexBytes[dataStart + 1] << 16) |
        (hexBytes[dataStart + 2] << 8) |
        hexBytes[dataStart + 3];
    return value * 0.1;
  }

  @visibleForTesting
  int findMileageHeader(List<int> bytes) {
    for (var i = 0; i < bytes.length - 1; i++) {
      if (bytes[i] == 0x41 && bytes[i + 1] == 0xA6) {
        return i;
      }
    }
    return -1;
  }

  /// Parses a Mode 01 PID `basePid` (00/20/40/60/...) supported-PIDs
  /// response — header `41 <basePid>` followed by a 4-byte bitmask, MSB
  /// first, where bit N (counting from the top) indicates support for PID
  /// `basePid + N + 1`. The top bit of the last byte therefore indicates
  /// PID `basePid + 0x20` — the next bank's query PID — which is set when a
  /// further bank of PIDs is available. Returns null if the header or 4
  /// data bytes aren't present.
  @visibleForTesting
  Set<int>? parseSupportedPidsResponse(String raw, int basePid) {
    final hexBytes = _parseHexBytes(raw);
    final headerIndex = findSupportedPidsHeader(hexBytes, basePid);
    if (headerIndex == -1) return null;
    final dataStart = headerIndex + 2;
    if (dataStart + 4 > hexBytes.length) return null;
    final bitmask = (hexBytes[dataStart] << 24) |
        (hexBytes[dataStart + 1] << 16) |
        (hexBytes[dataStart + 2] << 8) |
        hexBytes[dataStart + 3];
    final supported = <int>{};
    for (var bit = 0; bit < 32; bit++) {
      if ((bitmask & (1 << (31 - bit))) != 0) {
        supported.add(basePid + bit + 1);
      }
    }
    return supported;
  }

  /// Parses a response to a registered [PidDefinition] into an [ObdReading].
  /// Returns null if the `41 <pid>` header or its data bytes aren't present.
  @visibleForTesting
  ObdReading? parsePidResponse(String raw, PidDefinition def) {
    final hexBytes = _parseHexBytes(raw);
    final headerIndex = findSupportedPidsHeader(hexBytes, def.pid);
    if (headerIndex == -1) return null;
    final dataStart = headerIndex + 2;
    if (dataStart + def.dataBytes > hexBytes.length) return null;
    final data = hexBytes.sublist(dataStart, dataStart + def.dataBytes);
    return ObdReading(
      pid: def.pid,
      name: def.name,
      value: def.decode(data),
      unit: def.unit,
    );
  }

  @visibleForTesting
  int findSupportedPidsHeader(List<int> bytes, int basePid) {
    for (var i = 0; i < bytes.length - 1; i++) {
      if (bytes[i] == 0x41 && bytes[i + 1] == basePid) {
        return i;
      }
    }
    return -1;
  }

  List<int> _parseHexBytes(String raw) {
    final hexBytes = <int>[];
    for (final line in raw.split(RegExp(r'[\r\n]'))) {
      final tokens = line
          .trim()
          .split(RegExp(r'\s+'))
          .where((t) => RegExp(r'^[0-9A-Fa-f]{2}$').hasMatch(t));
      for (final token in tokens) {
        hexBytes.add(int.parse(token, radix: 16));
      }
    }
    return hexBytes;
  }

  void dispose() {
    _connectionStateController.close();
    _exchangeController.close();
  }
}
