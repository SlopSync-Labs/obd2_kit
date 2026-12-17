import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

const _fff0 = '0000fff0-0000-1000-8000-00805f9b34fb';
const _fff1 = '0000fff1-0000-1000-8000-00805f9b34fb';
const _fff2 = '0000fff2-0000-1000-8000-00805f9b34fb';
// Vendor GATT UUID: legitimately not a Bluetooth base UUID.
const _vendor = 'e7810a71-73ae-499d-8c15-faa9aef0c3f2';

/// A profile with two services, so index paths can be tested.
AdapterProfile _sample() => AdapterProfile(
      ble: const BleLayout(
        platform: 'android',
        advertisedName: 'VEEPEAK',
        advertisedServices: [_fff0],
        services: [
          GattServiceInfo(
            uuid: _fff0,
            characteristics: [
              GattCharacteristicInfo(uuid: _fff1, properties: ['notify']),
              GattCharacteristicInfo(uuid: _fff2, properties: ['write']),
            ],
          ),
          GattServiceInfo(
            uuid: _vendor,
            characteristics: [
              GattCharacteristicInfo(uuid: _vendor, properties: ['read']),
            ],
          ),
        ],
        writeCharacteristic: _fff2,
        notifyCharacteristic: _fff1,
        writeMode: 'withoutResponse',
        mtu: 23,
      ),
      ati: 'ELM327 v2.1',
      atrv: '14.5V',
      setUp: const {'ATZ': 'ELM327 v2.1', 'ATE0': 'OK'},
      firstRequest: const FirstRequest(outcome: 'data', elapsedMs: 120),
    );

/// Decoded JSON of [_sample], for editing in a test.
Map<String, Object?> _json() =>
    (jsonDecode(jsonEncode(_sample().toJson())) as Map).cast();

String _encode(Map<String, Object?> json) => jsonEncode(json);

Map<String, Object?> _map(Map<String, Object?> json, String key) =>
    (json[key]! as Map).cast();

List<String> _paths(List<ProfileProblem> problems) =>
    [for (final p in problems) p.path];

void main() {
  group('good profile', () {
    test('parses with no errors', () {
      final check = AdapterProfile.parse(_encode(_json()));
      expect(check.ok, isTrue);
      expect(check.errors, isEmpty);
      expect(check.notes, isEmpty);
      expect(check.profile!.ati, 'ELM327 v2.1');
      expect(check.profile!.ble!.services, hasLength(2));
    });

    test('a vendor GATT UUID is accepted', () {
      final check = AdapterProfile.parse(_encode(_json()));
      expect(check.errors, isEmpty);
    });
  });

  group('field types', () {
    test('wrong type in a nested list names the exact path', () {
      final json = _json();
      final ble = _map(json, 'ble');
      final services = (ble['services']! as List).cast<Map<String, Object?>>();
      final chars =
          (services[1]['characteristics']! as List).cast<Map<String, Object?>>();
      chars[0]['properties'] = 'read';

      final check = AdapterProfile.parse(_encode(json));
      expect(check.ok, isFalse);
      expect(check.profile, isNull);
      expect(
        _paths(check.errors),
        ['ble.services[1].characteristics[0].properties'],
      );
    });

    test('wrong type for mtu is flagged at ble.mtu', () {
      final json = _json();
      _map(json, 'ble')['mtu'] = 'big';
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['ble.mtu']);
    });

    test('missing required key is flagged', () {
      final json = _json()..remove('firstRequest');
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['firstRequest']);
      expect(check.errors.single.message, 'missing');
    });

    test('invalid writeMode is flagged', () {
      final json = _json();
      _map(json, 'ble')['writeMode'] = 'sometimes';
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['ble.writeMode']);
    });

    test('a non-object top level gives a file-level error', () {
      final check = AdapterProfile.parse('[1, 2]');
      expect(check.ok, isFalse);
      expect(_paths(check.errors), ['(file)']);
    });
  });

  group('schema version', () {
    test('an unsupported version is rejected with one error', () {
      final json = _json()..['schemaVersion'] = 2;
      final check = AdapterProfile.parse(_encode(json));
      expect(check.ok, isFalse);
      expect(check.profile, isNull);
      expect(_paths(check.errors), ['schemaVersion']);
      expect(check.errors.single.message, contains('version 2'));
    });

    test('a missing version is rejected', () {
      final json = _json()..remove('schemaVersion');
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['schemaVersion']);
    });
  });

  group('privacy', () {
    test('a VIN in a field is flagged', () {
      final json = _json();
      _map(json, 'identity')['ati'] = 'YS3ED55E300000000';
      final check = AdapterProfile.parse(_encode(json));
      expect(check.ok, isFalse);
      expect(_paths(check.errors), ['identity.ati']);
    });

    test('a VIN in an unknown field is flagged', () {
      final json = _json()..['comment'] = 'car is YS3ED55E300000000 ok';
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['comment']);
    });

    test('a Bluetooth address in a field is flagged', () {
      final json = _json();
      _map(json, 'ble')['advertisedName'] = '66:1E:87:C6:28:78';
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['ble.advertisedName']);
    });

    test('an iOS device UUID in a non-GATT field is flagged', () {
      final json = _json();
      _map(json, 'ble')['advertisedName'] =
          '7D3E1F0A-2B4C-4D5E-8F90-A1B2C3D4E5F6';
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['ble.advertisedName']);
    });

    test('a flagged value is not echoed in the report', () {
      final json = _json();
      _map(json, 'ble')['advertisedName'] = '66:1E:87:C6:28:78';
      _map(json, 'identity')['ati'] = 'YS3ED55E300000000';
      final check = AdapterProfile.parse(_encode(json));
      final report = check.errors.join('\n');
      expect(report, isNot(contains('66:1E')));
      expect(report, isNot(contains('YS3ED55E300000000')));
    });
  });

  group('UUID shape', () {
    test('a malformed GATT UUID is flagged', () {
      final json = _json();
      final services = (_map(json, 'ble')['services']! as List)
          .cast<Map<String, Object?>>();
      services[0]['uuid'] = 'not-a-uuid';
      final check = AdapterProfile.parse(_encode(json));
      expect(_paths(check.errors), ['ble.services[0].uuid']);
    });

    test('16-bit and 32-bit short forms are accepted', () {
      final json = _json();
      final ble = _map(json, 'ble');
      ble['advertisedServices'] = ['fff0', '0000fff0'];
      final check = AdapterProfile.parse(_encode(json));
      expect(check.errors, isEmpty);
    });
  });

  group('notes', () {
    test('unknown fields give notes, not errors', () {
      final json = _json()..['futureField'] = 1;
      _map(json, 'identity')['extra'] = 'x';
      final check = AdapterProfile.parse(_encode(json));
      expect(check.ok, isTrue);
      expect(check.errors, isEmpty);
      expect(
        _paths(check.notes),
        containsAll(['futureField', 'identity.extra']),
      );
    });

    test('an unknown property name is a note', () {
      final json = _json();
      final services = (_map(json, 'ble')['services']! as List)
          .cast<Map<String, Object?>>();
      final chars = (services[0]['characteristics']! as List)
          .cast<Map<String, Object?>>();
      chars[0]['properties'] = ['notify', 'broadcast'];
      final check = AdapterProfile.parse(_encode(json));
      expect(check.ok, isTrue);
      expect(
        _paths(check.notes),
        ['ble.services[0].characteristics[0].properties[1]'],
      );
    });
  });

  group('size and syntax', () {
    test('truncated JSON gives a clear error', () {
      final text = _encode(_json());
      final check = AdapterProfile.parse(text.substring(0, text.length - 30));
      expect(check.ok, isFalse);
      expect(check.profile, isNull);
      expect(_paths(check.errors), ['(file)']);
      expect(check.errors.single.message, startsWith('not valid JSON'));
    });

    test('a profile over 64 KB is rejected before decoding', () {
      final text = '{"libraryVersion":"${'a' * maxProfileBytes}"}';
      final check = AdapterProfile.parse(text);
      expect(check.ok, isFalse);
      expect(_paths(check.errors), ['(file)']);
      expect(check.errors.single.message, contains('limit'));
    });
  });
}
