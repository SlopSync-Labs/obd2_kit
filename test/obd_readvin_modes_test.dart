import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

// Obviously fake VIN, not a real one.
const fakeVin = 'ZZZTEST0000000000';

String _hex(int b) => b.toRadixString(16).toUpperCase().padLeft(2, '0');

/// KWP (ISO 9141) line: 48 6B 11, the data bytes, then a checksum byte.
List<String> _kwp(List<int> data) {
  final body = [0x48, 0x6B, 0x11, ...data];
  final checksum = body.fold(0, (a, b) => a + b) & 0xFF;
  return [...body, checksum].map(_hex).toList();
}

/// Headers-off Mode 09 lines for [fakeVin]: `49 02 <item>` then the bytes.
final _headersOffLines = <List<String>>[
  ['49', '02', '01', '00', '00', '00', '5A', '5A', '5A'],
  ['49', '02', '02', '54', '45', '53', '54', '30', '30'],
  ['49', '02', '03', '30', '30', '30', '30', '30', '30', '30', '30'],
];

/// Headers-on ISO-TP frames for [fakeVin] from module 7E8 (first frame,
/// then consecutive frames 1 to 3). Length 0x17 = 23 bytes.
final _isoTpLines7E8 = <List<String>>[
  ['7E8', '10', '17', '49', '02', '01', '00', '00', '00'],
  ['7E8', '21', '5A', '5A', '5A', '54', '45', '53', '54'],
  ['7E8', '22', '30', '30', '30', '30', '30', '30', '30'],
  ['7E8', '23', '30', '30', '30'],
];

/// Fake ELM327. It keeps the ATH/ATS state and formats hex bytes with or
/// without spaces to match, the way a real adapter does.
class FakeAdapter {
  FakeAdapter({
    required this.headersOnLines,
    required this.headersOffLines,
    this.ignoreHeaderCommand = false,
    this.rejectCommands = const {},
    this.timeoutCommands = const {},
    this.pauseOn,
  });

  /// 0902 lines while headers are on (ATH1).
  final List<List<String>> headersOnLines;

  /// 0902 lines while headers are off (ATH0).
  final List<List<String>> headersOffLines;

  /// Ignore ATH1 and ATH0, so the adapter always prints headers off.
  final bool ignoreHeaderCommand;

  /// Commands answered with `?`.
  final Set<String> rejectCommands;

  /// Commands that never answer (throw TimeoutException).
  final Set<String> timeoutCommands;

  /// If set, commands with this name wait on [pauseGate] before answering.
  final String? pauseOn;
  final pauseGate = Completer<void>();

  bool headers = false;
  bool spaces = true;
  final log = <String>[];

  /// Header and space state when 010C was answered.
  (bool, bool)? pidState;

  String _format(List<List<String>> lines) {
    final text = lines.map((l) => l.join(spaces ? ' ' : '')).join('\r');
    return '$text\r\r>';
  }

  Future<String> send(String cmd, {Duration? timeout}) async {
    final c = cmd.toUpperCase().replaceAll(' ', '');
    log.add(c);
    if (c == pauseOn) await pauseGate.future;
    if (timeoutCommands.contains(c)) {
      throw TimeoutException('fake adapter', timeout);
    }
    if (rejectCommands.contains(c)) return '?\r\r>';
    switch (c) {
      case 'ATH0':
        if (!ignoreHeaderCommand) headers = false;
        return 'OK\r\r>';
      case 'ATH1':
        if (!ignoreHeaderCommand) headers = true;
        return 'OK\r\r>';
      case 'ATS0':
        spaces = false;
        return 'OK\r\r>';
      case 'ATS1':
        spaces = true;
        return 'OK\r\r>';
      case 'ATD':
      case 'ATZ':
      case 'ATWS':
        headers = false;
        spaces = true;
        return 'ELM327 v2.2\r\r>';
      case '0902':
        return _format(headers ? headersOnLines : headersOffLines);
      case '010C':
        pidState = (headers, spaces);
        return spaces ? '41 0C 1A F8\r\r>' : '410C1AF8\r\r>';
    }
    if (c.startsWith('AT')) return 'OK\r\r>';
    return '?\r\r>';
  }
}

/// Scenario: how the adapter answers 0902, and whether it honours ATH.
class _Scenario {
  const _Scenario(this.name, this.make, {this.honoursHeaders = true});

  final String name;
  final FakeAdapter Function() make;
  final bool honoursHeaders;
}

final _scenarios = <_Scenario>[
  _Scenario(
    'headers-on ISO-TP',
    () => FakeAdapter(
      headersOnLines: _isoTpLines7E8,
      headersOffLines: _headersOffLines,
    ),
  ),
  _Scenario(
    'headers-on KWP',
    () => FakeAdapter(
      headersOnLines: [
        _kwp([0x49, 0x02, 0x01, 0x00, 0x00, 0x00, 0x5A, 0x5A, 0x5A]),
        _kwp([0x49, 0x02, 0x02, 0x54, 0x45, 0x53, 0x54, 0x30, 0x30]),
        _kwp([0x49, 0x02, 0x03, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30]),
      ],
      headersOffLines: _headersOffLines,
    ),
  ),
  _Scenario(
    'headers-off',
    () => FakeAdapter(
      headersOnLines: _headersOffLines,
      headersOffLines: _headersOffLines,
      ignoreHeaderCommand: true,
    ),
    honoursHeaders: false,
  ),
];

/// Caller setups applied through sendRaw before readVin runs.
const _callerSetups = <String, List<String>>{
  'session defaults': [],
  'ATS0': ['ATS0'],
  'ATH1': ['ATH1'],
  'ATS0 then ATH1': ['ATS0', 'ATH1'],
};

void main() {
  late Obd2Client client;

  setUp(() {
    client = Obd2Client();
  });

  tearDown(() {
    client.dispose();
  });

  group('session defaults', () {
    for (final s in _scenarios) {
      test('${s.name}: readVin returns the VIN and leaves modes at defaults',
          () async {
        final adapter = s.make();
        await client.attachTestSession(adapter.send);
        expect(await client.readVin(), fakeVin);
        expect(adapter.log.sublist(adapter.log.length - 2), ['ATH0', 'ATS1']);
        if (s.honoursHeaders) expect(adapter.headers, isFalse);
        expect(adapter.spaces, isTrue);
      });
    }
  });

  group('caller modes are kept', () {
    for (final s in _scenarios) {
      for (final setup in _callerSetups.entries) {
        test('${s.name}, caller ${setup.key}: VIN decodes and modes restored',
            () async {
          final adapter = s.make();
          await client.attachTestSession(adapter.send);
          for (final cmd in setup.value) {
            await client.sendRaw(cmd);
          }
          final callerSpaces = !setup.value.contains('ATS0');
          final callerHeaders = setup.value.contains('ATH1');

          expect(await client.readVin(), fakeVin);

          expect(adapter.spaces, callerSpaces);
          if (s.honoursHeaders) expect(adapter.headers, callerHeaders);
        });
      }
    }
  });

  group('sendRaw output is not changed', () {
    test('after ATS0, PID reads come back spaceless and VIN still decodes',
        () async {
      final adapter = _scenarios.first.make();
      await client.attachTestSession(adapter.send);
      await client.sendRaw('ATS0');

      expect(await client.readVin(), fakeVin);

      expect(await client.sendRaw('ATRV'), 'OK\r\r>');
      expect(await client.sendRaw('010C'), '410C1AF8\r\r>');
      expect(adapter.pidState, (false, false));
    });

    test('after ATH1, headers stay on and the VIN still decodes', () async {
      final adapter = _scenarios.first.make();
      await client.attachTestSession(adapter.send);
      await client.sendRaw('ATH1');

      expect(await client.readVin(), fakeVin);

      expect(adapter.headers, isTrue);
      expect(await client.sendRaw('010C'), '41 0C 1A F8\r\r>');
    });
  });

  group('mode tracking', () {
    test('ATD resets the remembered modes to the defaults', () async {
      final adapter = _scenarios.first.make();
      await client.attachTestSession(adapter.send);
      await client.sendRaw('ATH1');
      await client.sendRaw('ATS0');
      await client.sendRaw('ATD');

      expect(await client.readVin(), fakeVin);
      expect(adapter.headers, isFalse);
      expect(adapter.spaces, isTrue);
    });

    test('a rejected ATS0 does not change the remembered modes', () async {
      final adapter = FakeAdapter(
        headersOnLines: _isoTpLines7E8,
        headersOffLines: _headersOffLines,
        rejectCommands: {'ATS0'},
      );
      await client.attachTestSession(adapter.send);
      expect(await client.sendRaw('ATS0'), '?\r\r>');

      expect(await client.readVin(), fakeVin);
      expect(adapter.spaces, isTrue);
    });

    test('a failed restore still returns the VIN', () async {
      final adapter = FakeAdapter(
        headersOnLines: _isoTpLines7E8,
        headersOffLines: _headersOffLines,
        timeoutCommands: {'ATH0'},
      );
      await client.attachTestSession(adapter.send);

      expect(await client.readVin(), fakeVin);
      expect(adapter.log.last, 'ATS1');
    });
  });

  group('readVin parsing', () {
    test('ambiguous reply (two modules, different VINs) returns null',
        () async {
      final adapter = FakeAdapter(
        headersOnLines: [
          ['7E8', '10', '17', '49', '02', '01', '00', '00', '00'],
          ['7E9', '10', '17', '49', '02', '01', '00', '00', '00'],
          ['7E8', '21', '5A', '5A', '5A', '54', '45', '53', '54'],
          ['7E9', '21', '5A', '5A', '5A', '54', '45', '53', '54'],
          ['7E8', '22', '30', '30', '30', '30', '30', '30', '30'],
          ['7E9', '22', '30', '30', '30', '30', '30', '30', '30'],
          ['7E8', '23', '30', '30', '30'],
          ['7E9', '23', '30', '30', '31'],
        ],
        headersOffLines: _headersOffLines,
      );
      await client.attachTestSession(adapter.send);
      expect(await client.readVin(retryDelay: Duration.zero), isNull);
    });

    test('unparseable reply returns null', () async {
      final adapter = FakeAdapter(
        headersOnLines: [
          ['NO', 'DATA'],
        ],
        headersOffLines: _headersOffLines,
      );
      await client.attachTestSession(adapter.send);
      expect(await client.readVin(retryDelay: Duration.zero), isNull);
    });
  });

  group('readVin retries', () {
    test('UNABLE TO CONNECT, then the VIN: returns it on try 2', () async {
      final adapter = _scenarios.first.make();
      var unableLeft = 1;
      await client.attachTestSession((cmd, {timeout}) async {
        if (cmd == '0902' && unableLeft-- > 0) return 'UNABLE TO CONNECT\r\n>';
        return adapter.send(cmd, timeout: timeout);
      });
      final tries = <int>[];

      expect(
        await client.readVin(retryDelay: Duration.zero, onAttempt: tries.add),
        fakeVin,
      );

      expect(tries, [1, 2]);
      // The modes are still restored once, after the last try.
      expect(adapter.log.sublist(adapter.log.length - 2), ['ATH0', 'ATS1']);
    });

    test('UNABLE TO CONNECT on every try: gives null after attempts', () async {
      var reads = 0;
      await client.attachTestSession((cmd, {timeout}) async {
        if (cmd == '0902') {
          reads++;
          return 'UNABLE TO CONNECT\r\n>';
        }
        return 'OK\r\r>';
      });

      expect(await client.readVin(attempts: 3, retryDelay: Duration.zero),
          isNull);
      expect(reads, 3);
    });

    test('a timeout is not retried', () async {
      var reads = 0;
      await client.attachTestSession((cmd, {timeout}) async {
        if (cmd == '0902') {
          reads++;
          throw TimeoutException('no reply', timeout);
        }
        return 'OK\r\r>';
      });

      await expectLater(
        client.readVin(retryDelay: Duration.zero),
        throwsA(isA<TimeoutException>()),
      );
      expect(reads, 1);
    });
  });

  group('concurrency', () {
    test('a sendRaw issued during readVin runs after the modes are restored',
        () async {
      final adapter = FakeAdapter(
        headersOnLines: _isoTpLines7E8,
        headersOffLines: _headersOffLines,
        pauseOn: '0902',
      );
      await client.attachTestSession(adapter.send);

      final vin = client.readVin();
      // Let readVin reach the paused 0902 before queuing the raw command.
      await Future<void>.delayed(Duration.zero);
      final raw = client.sendRaw('010C');
      adapter.pauseGate.complete();

      expect(await vin, fakeVin);
      expect(await raw, '41 0C 1A F8\r\r>');
      expect(adapter.pidState, (false, true));
    });
  });
}
