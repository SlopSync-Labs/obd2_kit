import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:permission_handler/permission_handler.dart';

import 'debug_control.dart';
import 'nhtsa_service.dart';
import 'profile_screen.dart';
import 'raw_commands.dart';
import 'settings.dart';

void main() {
  runApp(const Obd2KitTesterApp());
}

class Obd2KitTesterApp extends StatefulWidget {
  const Obd2KitTesterApp({super.key});

  @override
  State<Obd2KitTesterApp> createState() => _Obd2KitTesterAppState();
}

class _Obd2KitTesterAppState extends State<Obd2KitTesterApp> {
  ThemeMode _themeMode = ThemeMode.system;
  Duration _pollInterval = AppSettings.defaultPollInterval;
  bool _showRaw = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final themeMode = await AppSettings.loadThemeMode();
    final pollInterval = await AppSettings.loadPollInterval();
    final showRaw = await AppSettings.loadShowRaw();
    if (!mounted) return;
    setState(() {
      _themeMode = themeMode;
      _pollInterval = pollInterval;
      _showRaw = showRaw;
    });
  }

  void _onShowRawChanged(bool show) {
    setState(() => _showRaw = show);
    AppSettings.saveShowRaw(show);
  }

  void _onThemeModeChanged(ThemeMode mode) {
    setState(() => _themeMode = mode);
    AppSettings.saveThemeMode(mode);
  }

  void _onPollIntervalChanged(Duration interval) {
    setState(() => _pollInterval = interval);
    AppSettings.savePollInterval(interval);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OBD2 Kit',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      themeMode: _themeMode,
      home: TesterHomePage(
        themeMode: _themeMode,
        onThemeModeChanged: _onThemeModeChanged,
        pollInterval: _pollInterval,
        onPollIntervalChanged: _onPollIntervalChanged,
        showRaw: _showRaw,
        onShowRawChanged: _onShowRawChanged,
      ),
    );
  }
}

/// One supported library function, wired to a button that invokes it and
/// shows its result inline — lets you sanity-check obd2_kit against real
/// hardware before wiring it into a consuming app.
class _PermissionsPermanentlyDenied implements Exception {}

class _Operation {
  _Operation(this.header, this.description, this.run, {this.pid});

  /// e.g. "Mode 01, PID 0x0C".
  final String header;

  /// e.g. "Engine RPM".
  final String description;

  final Future<String> Function(Obd2Client client) run;

  /// Set only for registered Mode 01 PID operations — lets the UI offer a
  /// live-watch toggle backed by [Obd2Client.watchPid].
  final int? pid;

  String? result;
  bool running = false;
  StreamSubscription<ObdReading?>? watchSub;

  /// Every adapter command and raw reply captured during the last run of this
  /// operation, including on failure. Null until the operation has run.
  List<ObdExchange>? exchanges;
}

class TesterHomePage extends StatefulWidget {
  const TesterHomePage({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.pollInterval,
    required this.onPollIntervalChanged,
    required this.showRaw,
    required this.onShowRawChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final Duration pollInterval;
  final ValueChanged<Duration> onPollIntervalChanged;
  final bool showRaw;
  final ValueChanged<bool> onShowRawChanged;

  @override
  State<TesterHomePage> createState() => _TesterHomePageState();
}

/// Items in the home page menu.
enum _HomeMenuItem { adapterProfile, settings }

class _TesterHomePageState extends State<TesterHomePage> {
  final _client = Obd2Client();

  void _onMenuSelected(_HomeMenuItem item) {
    switch (item) {
      case _HomeMenuItem.adapterProfile:
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ProfileScreen(
              client: _client,
              deviceId: _selectedDevice?.id,
            ),
          ),
        );
      case _HomeMenuItem.settings:
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          builder: (context) => SettingsSheet(
            themeMode: widget.themeMode,
            onThemeModeChanged: widget.onThemeModeChanged,
            pollInterval: widget.pollInterval,
            onPollIntervalChanged: widget.onPollIntervalChanged,
            showRaw: widget.showRaw,
            onShowRawChanged: widget.onShowRawChanged,
          ),
        );
    }
  }

  final List<ObdDevice> _devices = [];
  ObdDevice? _selectedDevice;
  bool _scanning = false;
  ObdConnectionState _connectionState = ObdConnectionState.disconnected;
  // Shown while connect retries, e.g. "Connecting, try 2 of 5".
  String? _connectProgress;

  // Raw command box: sends one line through Obd2Client.sendRaw.
  final _rawController = TextEditingController();
  bool _rawSending = false;
  String? _rawResult;

  // Debug only: a terminal can drive the app (see debug_control.dart), and
  // the traffic card shows the latest exchanges, from either side.
  late final DebugControl _debugControl;
  final List<ExchangeEntry> _liveTraffic = [];

  late final List<_Operation> _operations = [
    _Operation('Mode 09, PID 0x02', 'Read VIN', (client) async {
      final vin = await client.readVin();
      if (vin == null) return '(no VIN returned — adapter response unparseable)';
      final decoded = await decodeVin(vin);
      if (decoded == null) return '$vin (decode failed / not found)';
      final trimPart = decoded.trim != null ? ' ${decoded.trim}' : '';
      return '$vin\n${decoded.year} ${decoded.make} ${decoded.model}$trimPart';
    }),
    _Operation('Mode 01, PID 0xA6', 'Read Mileage', (client) async {
      final km = await client.readMileageKm();
      return km != null
          ? '${km.toStringAsFixed(1)} km'
          : '(not supported by this vehicle, or unparseable)';
    }),
    _Operation('Mode 01, PID 0x00/0x20/...', 'Locate Available PIDs', (client) async {
      final pids = await client.readSupportedPids();
      if (pids.isEmpty) return '(none reported / unparseable)';
      _populatePidOperations(pids);
      final sorted = pids.toList()..sort();
      final list =
          sorted.map((p) => '0x${p.toRadixString(16).padLeft(2, '0').toUpperCase()}').join(', ');
      return '${pids.length} supported: $list';
    }),
    _Operation('Mode 03', 'Read stored DTCs', (client) async {
      final codes = await client.readStoredDtcs();
      return codes.isEmpty ? 'No stored codes' : codes.join(', ');
    }),
    _Operation('Mode 07', 'Read pending DTCs', (client) async {
      final codes = await client.readPendingDtcs();
      return codes.isEmpty ? 'No pending codes' : codes.join(', ');
    }),
    _Operation('Mode 0A', 'Read permanent DTCs', (client) async {
      final codes = await client.readPermanentDtcs();
      return codes.isEmpty ? 'No permanent codes' : codes.join(', ');
    }),
    _Operation('Mode 02', 'Read freeze frame', (client) async {
      final dtc = await client.readFreezeFrameDtc();
      final rpm = await client.readFreezeFrame(pid: 0x0C);
      final rpmText = rpm?.reading?.toString() ?? 'no RPM in freeze frame';
      return 'Stored with: ${dtc ?? 'no code'}\n$rpmText';
    }),
    _Operation('Mode 05', 'Read O2 monitor (TID 01)', (client) async {
      final results = await client.readO2MonitorResults(tid: 0x01);
      if (results.isEmpty) return 'No data (CAN vehicles report this in Mode 06)';
      return results.map((r) => r.toString()).join('\n');
    }),
    _Operation('Mode 06', 'Read test results (MID 01)', (client) async {
      final results = await client.readTestResults(mid: 0x01);
      if (results.isEmpty) return 'No test results for MID 01';
      return results.map((r) => r.toString()).join('\n');
    }),
  ];

  /// Changes the vehicle, so no card shows it. Only the debug control server
  /// can run it, and only with `allowDangerous` (see `dangerousOperations`).
  late final List<_Operation> _debugOnlyOperations = [
    _Operation('Mode 04', 'Clear stored DTCs', (client) async {
      final acked = await client.clearDtcs(confirm: true);
      return acked == 0
          ? 'No module acknowledged the clear'
          : '$acked module(s) acknowledged the clear';
    }),
  ];

  final List<_Operation> _pidOperations = [];
  final List<_Operation> _unregisteredPidOperations = [];

  /// Builds one operation per registered PID the vehicle reports as
  /// supported, each run independently (rather than in one batched
  /// request) — real adapters can misbehave under a long back-to-back
  /// command sequence, so this keeps each read isolated and retriable on
  /// its own. PIDs the vehicle supports but that have no [mode01Pids] entry
  /// get a raw-bytes read instead, to help identify what they report before
  /// adding a decoder for them.
  void _populatePidOperations(Set<int> supportedPids) {
    final matched = mode01Pids.values.where((def) => supportedPids.contains(def.pid)).toList()
      ..sort((a, b) => a.pid.compareTo(b.pid));
    final unregistered = supportedPids.where((pid) => !mode01Pids.containsKey(pid)).toList()
      ..sort();
    setState(() {
      _pidOperations
        ..clear()
        ..addAll(matched.map((def) => _Operation(
              'Mode 01, PID 0x${def.pid.toRadixString(16).padLeft(2, '0').toUpperCase()}',
              def.name,
              (client) async {
                final reading = await client.readPid(def.pid);
                return reading?.toString() ?? '(unparseable)';
              },
              pid: def.pid,
            )));
      _unregisteredPidOperations
        ..clear()
        ..addAll(unregistered.map((pid) => _Operation(
              'Mode 01, PID 0x${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}',
              'Unidentified',
              (client) async {
                final bytes = await client.readPidRaw(pid);
                if (bytes.isEmpty) return '(no data)';
                return bytes.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');
              },
            )));
    });
  }

  @override
  void initState() {
    super.initState();
    _client.connectionState.listen((state) {
      setState(() => _connectionState = state);
      if (state != ObdConnectionState.connected) {
        _cancelAllWatches();
      }
    });
    // Debug log for every command, from functions and the raw box alike.
    // JSON-encoding shows hidden \r, \n and spaces.
    _client.exchanges.listen((e) {
      debugPrint(
        'OBD ${jsonEncode(e.command)} -> ${jsonEncode(e.response)}'
        '${e.timedOut ? ' (timed out)' : ''}',
      );
    });
    _debugControl = DebugControl(
      _client,
      DebugControlActions(
        raw: _rawFromControl,
        runOperation: _runOperationByName,
        connect: (id) => _connect(ObdDevice(id: id, platformName: id)),
        disconnect: _disconnect,
        control: _controlFromDebug,
      ),
    );
    _debugControl.liveExchanges.listen((entry) {
      if (!mounted) return;
      setState(() {
        _liveTraffic.add(entry);
        if (_liveTraffic.length > 50) _liveTraffic.removeAt(0);
      });
    });
    _debugControl.start();
  }

  /// Raw command sent by the debug server. Shows it in the raw box too, so the
  /// phone matches what the terminal sent.
  Future<String> _rawFromControl(String cmd, Duration timeout) async {
    if (mounted) {
      setState(() {
        _rawController.text = cmd;
        _rawSending = true;
        _rawResult = null;
      });
    }
    try {
      final reply = await _client.sendRaw(cmd, timeout: timeout);
      if (mounted) setState(() => _rawResult = 'Reply:\n$reply\n\nEscaped:\n${jsonEncode(reply)}');
      return reply;
    } catch (e) {
      if (mounted) setState(() => _rawResult = 'Error: $e');
      rethrow;
    } finally {
      if (mounted) setState(() => _rawSending = false);
    }
  }

  /// Runs a Mode 08 control test from the debug control server. The server
  /// checks `allowDangerous` before calling this.
  Future<String> _controlFromDebug(int tid, List<int> data) async {
    final results = await _client.controlComponent(
      tid: tid,
      data: data,
      allowDangerous: true,
    );
    if (results.isEmpty) return 'No reply';
    return results.map((r) => r.toString()).join('\n');
  }

  /// Runs the function card with this description, as the card's button does.
  Future<String> _runOperationByName(String name) async {
    final op = [..._operations, ..._debugOnlyOperations]
        .where((o) => o.description == name)
        .firstOrNull;
    if (op == null) throw ArgumentError('no function named "$name"');
    await _runOperation(op);
    return op.result ?? '';
  }

  /// Traffic from the last 50 exchanges, newest at the bottom. Debug builds only.
  Widget _buildLiveTrafficCard() {
    final theme = Theme.of(context);
    final shown = _liveTraffic.reversed.take(50).toList().reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Live traffic (debug)', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (shown.isEmpty)
          const Text('No commands yet. Send one, or drive the app from a terminal.')
        else
          for (final e in shown)
            Text(
              '${e.time.toIso8601String().substring(11, 23)}  '
              '${jsonEncode(e.command)} -> ${e.escaped}'
              '${e.timedOut ? '  (timed out)' : ''}',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
      ],
    );
  }

  void _cancelAllWatches() {
    for (final op in _pidOperations) {
      op.watchSub?.cancel();
      op.watchSub = null;
    }
  }

  void _toggleWatch(_Operation op) {
    if (op.watchSub != null) {
      op.watchSub!.cancel();
      setState(() => op.watchSub = null);
      return;
    }
    final sub = _client.watchPid(op.pid!, interval: widget.pollInterval).listen(
      (reading) {
        setState(() => op.result = reading?.toString() ?? '(unparseable)');
      },
      onError: (Object e) {
        setState(() {
          op.result = 'Error: $e';
          op.watchSub = null;
        });
      },
      cancelOnError: true,
    );
    setState(() => op.watchSub = sub);
  }

  @override
  void dispose() {
    _cancelAllWatches();
    _debugControl.stop();
    _rawController.dispose();
    _client.dispose();
    super.dispose();
  }

  /// Sends the raw box's command line and shows the reply exactly as the
  /// adapter sent it, with an escaped copy so `\r` and missing spaces show.
  Future<void> _sendRawCommand([String? override]) async {
    final cmd = (override ?? _rawController.text).trim().toUpperCase();
    if (cmd.isEmpty || _rawSending) return;
    if (override != null) _rawController.text = cmd;
    setState(() {
      _rawSending = true;
      _rawResult = null;
    });
    try {
      final reply = await _client.sendRaw(cmd);
      setState(() => _rawResult = 'Reply:\n$reply\n\nEscaped:\n${jsonEncode(reply)}');
    } catch (e) {
      setState(() => _rawResult = 'Error: $e');
    } finally {
      setState(() => _rawSending = false);
    }
  }

  void _fillRaw(String cmd) {
    _rawController.text = cmd;
    _rawController.selection = TextSelection.collapsed(offset: cmd.length);
  }

  Widget _buildRawCommandCard(bool connected) {
    const quick = ['ATS0', 'ATS1', 'ATH0', 'ATH1', 'ATRV', '010C', '0902'];
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Raw command', style: theme.textTheme.titleMedium),
            ),
            IconButton(
              tooltip: 'Command reference',
              icon: const Icon(Icons.info_outline),
              onPressed: () => showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => const RawCommandSheet(),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _rawController,
                enabled: connected && !_rawSending,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  hintText: 'e.g. ATS0 or 010C',
                  isDense: true,
                ),
                onSubmitted: connected ? (_) => _sendRawCommand() : null,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: connected && !_rawSending ? _sendRawCommand : null,
              child: _rawSending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Send'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final cmd in quick)
              ActionChip(
                label: Text(cmd, style: const TextStyle(fontFamily: 'monospace')),
                onPressed: connected && !_rawSending ? () => _fillRaw(cmd) : null,
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'ATS/ATH changes stay in effect until ATD or reconnect.',
          style: theme.textTheme.bodySmall,
        ),
        if (_rawResult != null) ...[
          const SizedBox(height: 8),
          SelectableText(
            _rawResult!,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ],
      ],
    );
  }

  /// Requests BLE permissions. Returns true if all were granted, false if
  /// denied but re-promptable, and throws [_PermissionsPermanentlyDenied] if
  /// any were permanently denied (Android won't show its dialog again in
  /// that case — the user has to grant it from system Settings instead).
  Future<bool> _requestBlePermissions() async {
    // Location isn't requested here: BLUETOOTH_SCAN is declared with
    // android:usesPermissionFlags="neverForLocation" in the manifest, so
    // Android 12+ doesn't require it. ACCESS_FINE_LOCATION is only declared
    // there for API <=30, where permission_handler would otherwise always
    // report it denied (the permission isn't registered above API 30),
    // permanently blocking the "all granted" check below.
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();
    if (statuses.values.any((s) => s.isPermanentlyDenied)) {
      throw _PermissionsPermanentlyDenied();
    }
    return statuses.values.every((s) => s.isGranted);
  }

  Future<void> _scan() async {
    try {
      final granted = await _requestBlePermissions();
      if (!granted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Bluetooth/location permissions are required to scan.'),
        ));
        return;
      }
    } on _PermissionsPermanentlyDenied {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text(
          'Permissions were denied. Grant them from system Settings to scan.',
        ),
        action: SnackBarAction(label: 'Open Settings', onPressed: openAppSettings),
      ));
      return;
    }

    setState(() {
      _devices.clear();
      _scanning = true;
    });
    try {
      await for (final device in _client.scan()) {
        if (!mounted) return;
        setState(() => _devices.add(device));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Scan failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _connect(ObdDevice device) async {
    setState(() {
      _selectedDevice = device;
      _connectProgress = 'Connecting, try 1 of $defaultAttempts';
    });
    try {
      await _client.connect(
        device,
        onAttempt: (n) {
          if (mounted) {
            setState(() =>
                _connectProgress = 'Connecting, try $n of $defaultAttempts');
          }
        },
      );
    } on ObdConnectError catch (e) {
      if (!mounted) return;
      final message = switch (e.stage) {
        ObdConnectStage.link =>
          'Could not reach the adapter after ${e.attempts} tries. Is it plugged in and powered?',
        ObdConnectStage.setup =>
          'Reached the adapter, but set-up failed after ${e.attempts} tries.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Connect failed: $e')));
    } finally {
      if (mounted) setState(() => _connectProgress = null);
    }
  }

  Future<void> _disconnect() async {
    await _client.disconnect();
    setState(() => _selectedDevice = null);
  }

  Future<void> _runOperation(_Operation op) async {
    setState(() {
      op.running = true;
      op.result = null;
      op.exchanges = null;
    });
    // Capture the exchanges this run produces from the library's own stream,
    // so the raw view is the reply the decoded result came from, not a second
    // command sent just to display it.
    final exchanges = <ObdExchange>[];
    final sub = _client.exchanges.listen(exchanges.add);
    try {
      final result = await op.run(_client);
      setState(() => op.result = result);
    } catch (e) {
      setState(() => op.result = 'Error: $e');
    } finally {
      await sub.cancel();
      setState(() {
        op.exchanges = exchanges;
        op.running = false;
      });
    }
  }

  /// Formats captured exchanges as the adapter sent them: each command, then
  /// the raw text received for it (including the `>` prompt and any error
  /// text such as `NO DATA`).
  String _formatExchanges(List<ObdExchange> exchanges) {
    return exchanges.map((e) {
      final header = e.timedOut ? '> ${e.command}  (timed out)' : '> ${e.command}';
      final reply = e.response.trim().isEmpty ? '(no reply text)' : e.response.trim();
      return '$header\n$reply';
    }).join('\n\n');
  }

  @override
  Widget build(BuildContext context) {
    final connected = _connectionState == ObdConnectionState.connected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OBD2 Kit'),
        actions: [
          PopupMenuButton<_HomeMenuItem>(
            tooltip: 'Menu',
            onSelected: (item) => _onMenuSelected(item),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _HomeMenuItem.adapterProfile,
                enabled: connected,
                child: const Text('Adapter profile'),
              ),
              const PopupMenuItem(
                value: _HomeMenuItem.settings,
                child: Text('Settings'),
              ),
            ],
          ),
        ],
      ),
      // SafeArea keeps the controls clear of the system navigation bar in
      // landscape (side edges) and at the bottom; the live traffic log at the
      // end of the list can then be scrolled fully into view.
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Connection', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('State: ${_connectionState.name}'),
                      if (_connectProgress != null)
                        Text(_connectProgress!,
                            style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (connected)
                  OutlinedButton(
                    onPressed: _disconnect,
                    child: const Text('Disconnect'),
                  )
                else
                  ElevatedButton(
                    onPressed: _scanning ? null : _scan,
                    child: Text(_scanning ? 'Scanning…' : 'Scan'),
                  ),
              ],
            ),
            if (!connected) ...[
              const SizedBox(height: 8),
              for (final device in _devices)
                ListTile(
                  title: Text(device.displayName),
                  subtitle: Text(device.id),
                  selected: device.id == _selectedDevice?.id,
                  onTap: () => _connect(device),
                ),
            ],
            const Divider(height: 32),
            _buildRawCommandCard(connected),
            const Divider(height: 32),
            if (kDebugMode) ...[
              _buildLiveTrafficCard(),
              const Divider(height: 32),
            ],
            Text('Functions', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final op in _operations) _buildOperationCard(op, connected),
            if (_pidOperations.isNotEmpty) ...[
              const Divider(height: 32),
              Text(
                'Supported PIDs (${_pidOperations.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final op in _pidOperations) _buildOperationCard(op, connected),
            ],
            if (_unregisteredPidOperations.isNotEmpty) ...[
              const Divider(height: 32),
              Text(
                'Unidentified PIDs (${_unregisteredPidOperations.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text(
                'Supported by this vehicle but not yet decoded by obd2_kit — '
                'run one to see its raw response bytes.',
              ),
              const SizedBox(height: 8),
              for (final op in _unregisteredPidOperations) _buildOperationCard(op, connected),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOperationCard(_Operation op, bool connected) {
    final watching = op.watchSub != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Text(op.header, style: Theme.of(context).textTheme.labelMedium),
                      if (watching) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'LIVE',
                            style: TextStyle(color: Colors.white, fontSize: 10),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (op.pid != null) ...[
                  OutlinedButton(
                    onPressed: connected ? () => _toggleWatch(op) : null,
                    child: Text(watching ? 'Stop' : 'Watch'),
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton(
                  onPressed: connected && !op.running && !watching ? () => _runOperation(op) : null,
                  child: op.running
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Run'),
                ),
              ],
            ),
            Text(op.description),
            if (op.result != null) ...[
              const SizedBox(height: 8),
              SelectableText(op.result!),
            ],
            if (widget.showRaw && op.exchanges != null && op.exchanges!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Raw adapter response', style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 4),
              SelectableText(
                _formatExchanges(op.exchanges!),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
