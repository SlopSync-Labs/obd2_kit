import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:example/debug_control.dart';

void main() {
  group('isDangerousCommand', () {
    test('ATZ and Mode 04 are refused', () {
      expect(isDangerousCommand('ATZ'), isTrue);
      expect(isDangerousCommand('atz'), isTrue);
      expect(isDangerousCommand('04'), isTrue);
      expect(isDangerousCommand('04 '), isTrue);
    });

    test('ordinary reads and init commands are allowed', () {
      expect(isDangerousCommand('ATRV'), isFalse);
      expect(isDangerousCommand('ATS0'), isFalse);
      expect(isDangerousCommand('0902'), isFalse);
      expect(isDangerousCommand('010C'), isFalse);
      expect(isDangerousCommand('ATWS'), isFalse);
    });
  });

  group('ExchangeLog', () {
    final t = DateTime(2026, 12, 16);

    test('numbers entries and returns those after a sequence number', () {
      final log = ExchangeLog();
      log.add(const ObdExchange('ATRV', 'OK\r\r>'), time: t);
      log.add(const ObdExchange('010C', '41 0C 1A F8\r\r>'), time: t);

      expect(log.since(0).map((e) => e.seq), [1, 2]);
      expect(log.since(1).map((e) => e.command), ['010C']);
      expect(log.since(2), isEmpty);
    });

    test('keeps only the newest entries up to capacity', () {
      final log = ExchangeLog(capacity: 2);
      for (final cmd in ['A', 'B', 'C']) {
        log.add(ObdExchange(cmd, '>'), time: t);
      }

      expect(log.since(0).map((e) => e.command), ['B', 'C']);
    });

    test('entry keeps timeouts and escapes the reply', () {
      final log = ExchangeLog();
      final entry = log.add(
        const ObdExchange('0100', 'SEARCHING...', timedOut: true),
        time: t,
      );

      expect(entry.timedOut, isTrue);
      expect(entry.escaped, '"SEARCHING..."');
      expect(entry.toJson()['timedOut'], isTrue);
    });

    test('escaped shows carriage returns', () {
      final entry = ExchangeLog().add(
        const ObdExchange('ATRV', 'OK\r\r>'),
        time: t,
      );
      expect(entry.escaped, '"OK\\r\\r>"');
    });
  });

  group('Mode 08 from the debug server', () {
    test('a raw 08 command is refused without allowDangerous', () {
      expect(isDangerousCommand('08 01'), isTrue);
      expect(isDangerousCommand('0801'), isTrue);
    });

    test('parseControlRequest reads tid and data', () {
      final r = parseControlRequest({'tid': 1, 'data': [2, 3]});
      expect(r.tid, 1);
      expect(r.data, [2, 3]);
    });

    test('parseControlRequest defaults data to empty', () {
      expect(parseControlRequest({'tid': 1}).data, isEmpty);
    });

    test('parseControlRequest rejects a bad tid or data byte', () {
      expect(() => parseControlRequest({'tid': 256}),
          throwsA(isA<FormatException>()));
      expect(() => parseControlRequest({'tid': '01'}),
          throwsA(isA<FormatException>()));
      expect(() => parseControlRequest({'tid': 1, 'data': [300]}),
          throwsA(isA<FormatException>()));
      expect(() => parseControlRequest({'tid': 1, 'data': 'x'}),
          throwsA(isA<FormatException>()));
    });
  });
}
