import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:obd2_kit/src/obd_battery.dart';

void main() {
  group('parseBatteryVoltage', () {
    test('reply with V suffix', () {
      expect(parseBatteryVoltage('12.6V'), 12.6);
    });

    test('reply without V suffix', () {
      expect(parseBatteryVoltage('12.6'), 12.6);
    });

    test('recorded reply with prompt and trailing CR', () {
      expect(parseBatteryVoltage('14.5V\r\r>'), 14.5);
    });

    test('lowercase v and surrounding spaces', () {
      expect(parseBatteryVoltage('  12.4 v \r\n>'), 12.4);
    });

    test('echoed ATRV line before the value is ignored', () {
      expect(parseBatteryVoltage('ATRV\r12.4V\r\r>'), 12.4);
    });

    test('? (command rejected) is null', () {
      expect(parseBatteryVoltage('?\r\r>'), isNull);
    });

    test('NO DATA is null', () {
      expect(parseBatteryVoltage('NO DATA\r\r>'), isNull);
    });

    test('empty reply is null', () {
      expect(parseBatteryVoltage(''), isNull);
      expect(parseBatteryVoltage('\r\r>'), isNull);
    });

    test('other text is null', () {
      expect(parseBatteryVoltage('ERROR\r\r>'), isNull);
      expect(parseBatteryVoltage('OK\r\r>'), isNull);
    });
  });

  group('readBatteryVoltage', () {
    late Obd2Client client;
    late List<String> sent;

    Future<void> attach(
      Future<String> Function(String cmd, Duration? timeout) answer,
    ) async {
      client = Obd2Client();
      sent = [];
      await client.attachTestSession((cmd, {timeout}) async {
        sent.add(cmd);
        if (cmd.startsWith('AT') && cmd != 'ATRV') return 'OK\r\r>';
        return answer(cmd, timeout);
      });
      sent.clear();
    }

    test('returns the voltage and sends only ATRV', () async {
      await attach((cmd, _) async => '12.6V\r\r>');

      final volts = await client.readBatteryVoltage();

      expect(volts, 12.6);
      expect(sent, ['ATRV']);
    });

    test('plain number reply', () async {
      await attach((cmd, _) async => '12.6\r\r>');

      expect(await client.readBatteryVoltage(), 12.6);
    });

    test('? reply gives null without throwing', () async {
      await attach((cmd, _) async => '?\r\r>');

      expect(await client.readBatteryVoltage(), isNull);
    });

    test('NO DATA reply gives null without throwing', () async {
      await attach((cmd, _) async => 'NO DATA\r\r>');

      expect(await client.readBatteryVoltage(), isNull);
    });

    test('timeout gives null without throwing', () async {
      await attach((cmd, _) async => throw TimeoutException('no answer'));

      expect(await client.readBatteryVoltage(), isNull);
    });
  });
}
