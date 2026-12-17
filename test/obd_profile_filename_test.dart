import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

AdapterProfile _profile({
  String? advertisedName = 'VEEPEAK',
  String? platform = 'android',
  String? stdi,
  bool withBle = true,
}) => AdapterProfile(
  ble: withBle
      ? BleLayout(
          platform: platform!,
          advertisedName: advertisedName,
          advertisedServices: const [],
          services: const [],
          writeCharacteristic: 'fff2',
          notifyCharacteristic: 'fff1',
          writeMode: 'withoutResponse',
          mtu: 23,
        )
      : null,
  ati: 'ELM327 v2.1',
  stdi: stdi,
);

final _capturedAt = DateTime.utc(2026, 12, 17, 2, 15, 9);

void main() {
  group('profileSlug', () {
    test('lower-cases and turns separators into hyphens', () {
      expect(profileSlug('VEEPEAK'), 'veepeak');
      expect(profileSlug('OBDLink MX+ (R1.2)'), 'obdlink-mx-r1-2');
    });

    test('a run of underscores and dots becomes one hyphen', () {
      expect(profileSlug('a__b..c'), 'a-b-c');
    });

    test('trims leading and trailing hyphens', () {
      expect(profileSlug('  --VEEPEAK--  '), 'veepeak');
    });

    test('is empty when nothing is left', () {
      expect(profileSlug('  ..  '), '');
    });

    test('caps the length at 32 characters without a trailing hyphen', () {
      final slug = profileSlug('${'a' * 31} bbbb');
      expect(slug.length, lessThanOrEqualTo(maxSlugLength));
      expect(slug.endsWith('-'), isFalse);
    });
  });

  group('adapterProfileFileName', () {
    test('no model: name, platform, timestamp', () {
      expect(
        adapterProfileFileName(_profile(), _capturedAt),
        'veepeak_android_20261217T0215Z.json',
      );
    });

    test('a reported STDI adds the model part', () {
      expect(
        adapterProfileFileName(
          _profile(advertisedName: 'OBDLink', stdi: 'OBDLink MX-R1.2'),
          _capturedAt,
        ),
        'obdlink_obdlink-mx-r1-2_android_20261217T0215Z.json',
      );
    });

    test('a null advertised name falls back to adapter', () {
      expect(
        adapterProfileFileName(_profile(advertisedName: null), _capturedAt),
        'adapter_android_20261217T0215Z.json',
      );
    });

    test('no BLE section gives platform unknown', () {
      expect(
        adapterProfileFileName(_profile(withBle: false), _capturedAt),
        'adapter_unknown_20261217T0215Z.json',
      );
    });

    test('the timestamp is UTC, whatever zone the time was made in', () {
      final local = DateTime.utc(2026, 12, 17, 2, 15).toLocal();
      expect(
        adapterProfileFileName(_profile(), local),
        'veepeak_android_20261217T0215Z.json',
      );
    });

    test('the platform keeps its case', () {
      expect(
        adapterProfileFileName(_profile(platform: 'iOS'), _capturedAt),
        'veepeak_iOS_20261217T0215Z.json',
      );
    });

    test('every generated name passes the rule', () {
      final names = [
        adapterProfileFileName(_profile(), _capturedAt),
        adapterProfileFileName(
          _profile(advertisedName: 'OBDLink', stdi: 'OBDLink MX-R1.2'),
          _capturedAt,
        ),
        adapterProfileFileName(_profile(advertisedName: null), _capturedAt),
      ];
      for (final name in names) {
        expect(isAdapterProfileFileName(name), isTrue, reason: name);
      }
    });
  });

  group('isAdapterProfileFileName', () {
    test('accepts the name with and without a model', () {
      expect(
        isAdapterProfileFileName('veepeak_android_20261217T0215Z.json'),
        isTrue,
      );
      expect(
        isAdapterProfileFileName(
          'obdlink_obdlink-mx_android_20261217T0215Z.json',
        ),
        isTrue,
      );
    });

    test('rejects a name with no timestamp', () {
      expect(isAdapterProfileFileName('veepeak_android.json'), isFalse);
    });

    test('rejects a timestamp that is not last', () {
      expect(
        isAdapterProfileFileName('veepeak_20261217T0215Z_android.json'),
        isFalse,
      );
    });

    test('rejects an upper-case name part', () {
      expect(
        isAdapterProfileFileName('VEEPEAK_android_20261217T0215Z.json'),
        isFalse,
      );
    });

    test('rejects a dot inside the timestamp', () {
      expect(
        isAdapterProfileFileName('veepeak_android_20261217.0215Z.json'),
        isFalse,
      );
    });

    test('rejects more than four parts', () {
      expect(
        isAdapterProfileFileName('a_b_c_android_20261217T0215Z.json'),
        isFalse,
      );
    });

    test('rejects the old <slug>.<platform>.json form', () {
      expect(isAdapterProfileFileName('veepeak.android.json'), isFalse);
    });
  });

  test('profileFileNamePlatform returns the platform part', () {
    expect(
      profileFileNamePlatform('obdlink_obdlink-mx_iOS_20261217T0215Z.json'),
      'iOS',
    );
    expect(profileFileNamePlatform('veepeak.android.json'), isNull);
  });
}
