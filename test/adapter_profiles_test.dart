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
        expect(
          check.errors,
          isEmpty,
          reason: check.errors.join('\n'),
        );
        expect(check.profile!.schemaVersion, adapterProfileSchemaVersion);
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
