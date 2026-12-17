import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

/// Checks every committed profile in `adapter_profiles/`, so a file cannot
/// go in with a device ID or a VIN in it.
void main() {
  final dir = Directory('adapter_profiles');
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList();

  // Bluetooth address, e.g. 66:1E:87:C6:28:78 (Android device ID).
  final macAddress = RegExp(r'([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}');
  // A UUID other than the standard Bluetooth base UUID that service and
  // characteristic UUIDs use. An iOS device ID is a UUID of this form.
  final uuid = RegExp(
    r'[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}',
  );
  // A 17-character VIN (VINs never use I, O or Q).
  final vin = RegExp(r'[A-HJ-NPR-Z0-9]{17}');

  test('the profile folder exists', () {
    expect(dir.existsSync(), isTrue);
  });

  for (final file in files) {
    final name = file.uri.pathSegments.last;

    group(name, () {
      final text = file.readAsStringSync();

      test('is a valid profile for the current schema', () {
        final json = jsonDecode(text) as Map<String, Object?>;
        final profile = AdapterProfile.fromJson(json);
        expect(profile.schemaVersion, adapterProfileSchemaVersion);
      });

      test('has no device ID or VIN', () {
        expect(macAddress.hasMatch(text), isFalse, reason: 'MAC address');
        for (final match in uuid.allMatches(text)) {
          expect(
            match.group(0)!.endsWith('-00805f9b34fb'),
            isTrue,
            reason: 'UUID that is not a standard Bluetooth UUID',
          );
        }
        expect(vin.hasMatch(text), isFalse, reason: 'VIN-like string');
      });

      test('file name is <slug>.<platform>.json', () {
        final json = jsonDecode(text) as Map<String, Object?>;
        final platform = (json['ble'] as Map<String, Object?>?)?['platform'];
        expect(
          RegExp(r'^[a-z0-9-]+\.[A-Za-z]+\.json$').hasMatch(name),
          isTrue,
          reason: 'name should be <slug>.<platform>.json',
        );
        if (platform != null) {
          expect(name, endsWith('.$platform.json'));
        }
      });
    });
  }
}
