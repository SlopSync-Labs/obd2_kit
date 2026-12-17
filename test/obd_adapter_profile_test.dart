import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:obd2_kit/src/obd_adapter_profile.dart';

/// Fake ELM327. Each command gets its recorded reply; a command with no
/// recorded reply times out. Every command sent is appended to [log].
Future<String> Function(String, {Duration? timeout}) fakeAdapter(
  List<String> log,
  Map<String, String> replies,
) {
  return (cmd, {timeout}) async {
    log.add(cmd);
    final reply = replies[cmd];
    if (reply == null) {
      throw TimeoutException('no reply to $cmd', timeout);
    }
    return reply;
  };
}

/// Recorded replies for a healthy clone, with the set-up commands that
/// the library runs on every session.
Map<String, String> healthyReplies() => {
      'ATWS': 'ELM327 v1.5\r\r>',
      'ATE0': 'OK\r\r>',
      'ATL0': 'OK\r\r>',
      'ATSP0': 'OK\r\r>',
      'ATI': 'ELM327 v1.5\r\r>',
      'AT@1': 'OBDII to RS232 Interpreter\r\r>',
      'ATRV': '14.5V\r\r>',
      'STDI': '?\r\r>',
      'STI': '?\r\r>',
    };

const fakeDeviceId = '66:1E:87:C6:28:78';

void main() {
  group('captureProfile', () {
    test('records identity, set-up replies and the first 0100', () async {
      final log = <String>[];
      final replies = healthyReplies()
        ..['0100'] = 'SEARCHING...\r\nUNABLE TO CONNECT\r\n>';
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter(log, replies));

      // The app's first request after connect is the one the profile records.
      await client.sendRaw('0100');

      final profile = await client.captureProfile();

      expect(profile.ati, 'ELM327 v1.5');
      expect(profile.atAt1, 'OBDII to RS232 Interpreter');
      expect(profile.atrv, '14.5V');
      expect(profile.stdi, isNull, reason: 'clone answers ? to STDI');
      expect(profile.sti, isNull, reason: 'clone answers ? to STI');
      expect(profile.setUp, {
        'ATWS': 'ELM327 v1.5',
        'ATE0': 'OK',
        'ATL0': 'OK',
        'ATSP0': 'OK',
      });
      expect(profile.firstRequest, isNotNull);
      expect(
        profile.firstRequest!.outcome,
        'SEARCHING... UNABLE TO CONNECT',
      );
    });

    test('a rejected command gives a null field and keeps the rest', () async {
      final log = <String>[];
      final replies = healthyReplies()..['ATI'] = '?\r\r>';
      replies['ATRV'] = 'NO DATA\r\r>';
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter(log, replies));

      final profile = await client.captureProfile();

      expect(profile.ati, isNull);
      expect(profile.atrv, isNull);
      expect(profile.atAt1, 'OBDII to RS232 Interpreter');
    });

    test('a timed-out command gives a null field and keeps the rest', () async {
      final log = <String>[];
      final replies = healthyReplies()..remove('AT@1');
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter(log, replies));

      final profile = await client.captureProfile(
        timeout: const Duration(milliseconds: 10),
      );

      expect(profile.atAt1, isNull);
      expect(profile.ati, 'ELM327 v1.5');
      expect(profile.atrv, '14.5V');
    });

    test('STN-only commands are recorded when the chip answers them', () async {
      final log = <String>[];
      final replies = healthyReplies()
        ..['STDI'] = 'STN1110\r\r>'
        ..['STI'] = 'STN1110 v5.1.2\r\r>';
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter(log, replies));

      final profile = await client.captureProfile();

      expect(profile.stdi, 'STN1110');
      expect(profile.sti, 'STN1110 v5.1.2');
    });

    test('a 0100 that returns data is recorded without the bytes', () async {
      final log = <String>[];
      final replies = healthyReplies()
        ..['0100'] = '41 00 BE 3F B8 10\r\r>';
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter(log, replies));
      await client.sendRaw('0100');

      final profile = await client.captureProfile();

      expect(profile.firstRequest!.outcome, 'data');
      final text = jsonEncode(profile.toJson()) + profile.toText();
      expect(text, isNot(contains('BE 3F')));
      expect(text, isNot(contains('41 00')));
    });

    test('only the first 0100 is recorded', () async {
      final log = <String>[];
      final replies = healthyReplies();
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter(log, replies));

      await expectLater(
        client.sendRaw('0100'),
        throwsA(isA<ObdTimeout>()),
      );
      replies['0100'] = '41 00 BE 3F B8 10\r\r>';
      await client.sendRaw('0100');

      final profile = await client.captureProfile();
      expect(profile.firstRequest!.outcome, 'timeout');
    });

    test('sends only read-only commands and never ATZ', () async {
      final log = <String>[];
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter(log, healthyReplies()));
      log.clear();

      await client.captureProfile();

      expect(log, isNot(contains('ATZ')));
      expect(
        log.toSet(),
        {'ATI', 'AT@1', 'ATRV', 'STDI', 'STI'},
        reason: 'captureProfile sends the identity probes and nothing else',
      );
    });

    test('a session with no BLE link has no layout', () async {
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter([], healthyReplies()));

      final profile = await client.captureProfile();

      expect(profile.ble, isNull);
    });

    test('includes the BLE layout of the session', () async {
      final client = Obd2Client();
      await client.attachTestSession(fakeAdapter([], healthyReplies()));
      client.setBleLayoutForTest(fakeLayout());

      final profile = await client.captureProfile();

      expect(profile.ble, isNotNull);
      expect(profile.ble!.writeCharacteristic, 'fff1');
      expect(profile.ble!.notifyCharacteristic, 'fff2');
      expect(profile.ble!.writeMode, 'withoutResponse');
      expect(profile.ble!.mtu, 185);
    });
  });

  group('AdapterProfile output', () {
    test('toJson carries schemaVersion and the library version', () {
      final json = AdapterProfile().toJson();
      expect(json['schemaVersion'], adapterProfileSchemaVersion);
      expect(json['schemaVersion'], 1);
      expect(json['libraryVersion'], obd2KitVersion);
    });

    test('library version matches pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*(\S+)', multiLine: true)
          .firstMatch(pubspec);
      expect(match, isNotNull);
      expect(obd2KitVersion, match!.group(1));
    });

    test('fromJson reads back what toJson wrote', () {
      final profile = AdapterProfile(
        ble: fakeLayout(),
        ati: 'ELM327 v1.5',
        atrv: '14.5V',
        setUp: const {'ATWS': 'ELM327 v1.5', 'ATSP0': null},
        firstRequest: const FirstRequest(
          outcome: 'SEARCHING... UNABLE TO CONNECT',
          elapsedMs: 4210,
        ),
      );

      final back = AdapterProfile.fromJson(
        jsonDecode(jsonEncode(profile.toJson())) as Map<String, Object?>,
      );

      expect(jsonEncode(back.toJson()), jsonEncode(profile.toJson()));
    });

    test('fromJson rejects an unknown schema version', () {
      final json = AdapterProfile().toJson()..['schemaVersion'] = 99;
      expect(
        () => AdapterProfile.fromJson(json),
        throwsA(isA<FormatException>()),
      );
    });

    test('toText shows missing fields as no answer', () {
      final text = AdapterProfile(ati: 'ELM327 v1.5').toText();
      expect(text, contains('ATI: ELM327 v1.5'));
      expect(text, contains('ATRV: (no answer)'));
    });

    test('no device ID and no VIN in the JSON or text', () {
      final profile = AdapterProfile(
        ble: fakeLayout(),
        ati: 'ELM327 v1.5',
        atAt1: 'OBDII to RS232 Interpreter',
        atrv: '14.5V',
        setUp: const {'ATWS': 'ELM327 v1.5'},
        firstRequest: const FirstRequest(outcome: 'data', elapsedMs: 120),
      );
      final json = jsonEncode(profile.toJson());
      final text = profile.toText();

      expect(json, isNot(contains(fakeDeviceId)));
      expect(text, isNot(contains(fakeDeviceId)));
      // A 17-character VIN: no I, O or Q, which VINs never use.
      final vin = RegExp(r'[A-HJ-NPR-Z0-9]{17}');
      expect(vin.hasMatch(json), isFalse);
      expect(vin.hasMatch(text), isFalse);
    });

    test('a layout without a name holds no ID', () {
      // The client drops the name when it equals the device ID.
      final layout = fakeLayout(advertisedName: null);
      final json = jsonEncode(AdapterProfile(ble: layout).toJson());
      expect(json, isNot(contains(fakeDeviceId)));
      expect(json, contains('"advertisedName":null'));
    });
  });

  group('GATT layout', () {
    test('a fake GATT table gives the expected layout', () {
      final layout = fakeLayout();
      final json = layout.toJson();

      expect(json['platform'], 'android');
      expect(json['advertisedName'], 'VEEPEAK');
      expect(json['advertisedServices'], ['fff0']);
      expect(json['writeCharacteristic'], 'fff1');
      expect(json['notifyCharacteristic'], 'fff2');
      expect(json['writeMode'], 'withoutResponse');
      expect(json['mtu'], 185);
      final services = json['services']! as List<Object?>;
      expect(services, hasLength(2));
      final serial = services.first! as Map<String, Object?>;
      expect(serial['uuid'], 'fff0');
      final chars = serial['characteristics']! as List<Object?>;
      expect(
        chars.map((c) => (c! as Map<String, Object?>)['properties']),
        [
          ['writeWithoutResponse'],
          ['notify'],
        ],
      );
    });

    test('a layout round-trips through JSON', () {
      final layout = fakeLayout();
      final back = BleLayout.fromJson(
        jsonDecode(jsonEncode(layout.toJson())) as Map<String, Object?>,
      );
      expect(jsonEncode(back.toJson()), jsonEncode(layout.toJson()));
    });
  });

  group('reply helpers', () {
    test('identityValue drops rejected and empty replies', () {
      expect(identityValue('?\r\r>'), isNull);
      expect(identityValue('NO DATA\r\r>'), isNull);
      expect(identityValue('UNABLE TO CONNECT\r>'), isNull);
      expect(identityValue('>'), isNull);
      expect(identityValue('14.5V\r\r>'), '14.5V');
    });

    test('cleanProfileReply joins lines and drops the prompt', () {
      expect(
        cleanProfileReply('SEARCHING...\r\nUNABLE TO CONNECT\r\n>'),
        'SEARCHING... UNABLE TO CONNECT',
      );
    });
  });
}

BleLayout fakeLayout({String? advertisedName = 'VEEPEAK'}) {
  return BleLayout(
    platform: 'android',
    advertisedName: advertisedName,
    advertisedServices: const ['fff0'],
    services: const [
      GattServiceInfo(
        uuid: 'fff0',
        characteristics: [
          GattCharacteristicInfo(
            uuid: 'fff1',
            properties: ['writeWithoutResponse'],
          ),
          GattCharacteristicInfo(uuid: 'fff2', properties: ['notify']),
        ],
      ),
      GattServiceInfo(
        uuid: '1800',
        characteristics: [
          GattCharacteristicInfo(uuid: '2a00', properties: ['read']),
        ],
      ),
    ],
    writeCharacteristic: 'fff1',
    notifyCharacteristic: 'fff2',
    writeMode: 'withoutResponse',
    mtu: 185,
  );
}
