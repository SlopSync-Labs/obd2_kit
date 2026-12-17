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

  test('the profile folder exists', () {
    expect(dir.existsSync(), isTrue);
  });

  for (final file in files) {
    final name = file.uri.pathSegments.last;

    group(name, () {
      final text = file.readAsStringSync();

      test('passes the profile check (schema, types, privacy)', () {
        final check = AdapterProfile.parse(text);
        expect(check.errors, isEmpty, reason: check.errors.join('\n'));
        expect(check.profile!.schemaVersion, adapterProfileSchemaVersion);
      });

      test('file name follows <name>_<model>_<platform>_<timestamp>.json', () {
        final json = jsonDecode(text) as Map<String, Object?>;
        final platform = (json['ble'] as Map<String, Object?>?)?['platform'];
        expect(
          isAdapterProfileFileName(name),
          isTrue,
          reason:
              'name should be <name>_<model>_<platform>_<timestamp>.json, '
              'with the model left out when the adapter reports none',
        );
        if (platform != null) {
          expect(profileFileNamePlatform(name), platform);
        }
      });
    });
  }
}
