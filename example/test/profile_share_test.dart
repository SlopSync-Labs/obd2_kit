import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:example/profile_share.dart';

AdapterProfile _sample({String? ati, String? advertisedName}) => AdapterProfile(
      ble: BleLayout(
        platform: 'android',
        advertisedName: advertisedName ?? 'VEEPEAK',
        advertisedServices: const ['fff0'],
        services: const [
          GattServiceInfo(
            uuid: 'fff0',
            characteristics: [
              GattCharacteristicInfo(uuid: 'fff1', properties: ['notify']),
            ],
          ),
        ],
        writeCharacteristic: 'fff2',
        notifyCharacteristic: 'fff1',
        writeMode: 'withoutResponse',
        mtu: 23,
      ),
      ati: ati ?? 'ELM327 v2.1',
      atrv: '14.5V',
      setUp: const {'ATZ': 'ELM327 v2.1'},
      firstRequest: const FirstRequest(outcome: 'data', elapsedMs: 120),
    );

void main() {
  test('profileJsonText decodes back to the profile map', () {
    final profile = _sample();
    final text = profileJsonText(profile);
    expect(jsonDecode(text), profile.toJson());
  });

  test('profileJsonText is indented for reading', () {
    expect(profileJsonText(_sample()), contains('\n  "schemaVersion": 1'));
  });

  test('a normal profile passes the sharing check', () {
    final check = checkForSharing(_sample());
    expect(check.ok, isTrue);
    expect(check.errors, isEmpty);
  });

  test('a VIN in the identity is an error at identity.ati', () {
    final check = checkForSharing(_sample(ati: 'YS3ED55E300000000'));
    expect(check.ok, isFalse);
    expect(check.errors.map((p) => p.path), ['identity.ati']);
  });

  test('a Bluetooth address in the advertised name is an error', () {
    final check = checkForSharing(_sample(advertisedName: '66:1E:87:C6:28:78'));
    expect(check.ok, isFalse);
    expect(check.errors.map((p) => p.path), ['ble.advertisedName']);
  });
}
