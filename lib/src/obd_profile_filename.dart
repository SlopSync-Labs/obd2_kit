import 'obd_adapter_profile.dart';

/// Longest slug used for the brand or the model part of a file name.
const int maxSlugLength = 32;

/// Lower-case letters and digits, with each run of anything else (including
/// `_` and `.`) turned into one hyphen. Returns '' when nothing is left.
String profileSlug(String text) {
  final slug = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.length <= maxSlugLength) return slug;
  return slug.substring(0, maxSlugLength).replaceAll(RegExp(r'-+$'), '');
}

/// File name for a captured profile:
///
///     <name>_<model>_<platform>_<timestamp>.json
///     <name>_<platform>_<timestamp>.json            (no model reported)
///
/// `<name>` is the slug of the advertised BLE name (`adapter` when there is
/// none). `<model>` is the slug of `STDI`, which only STN chips answer; the
/// generic `ATI` and `AT@1` strings are not used. `<platform>` is the BLE
/// platform, or `unknown` without a BLE section. `<timestamp>` is the capture
/// time in UTC as `YYYYMMDDTHHMMZ`. Only data already in the profile is used,
/// so the name needs no typed input.
String adapterProfileFileName(AdapterProfile profile, DateTime capturedAt) {
  final advertised = profile.ble?.advertisedName;
  var name = advertised == null ? '' : profileSlug(advertised);
  if (name.isEmpty) name = 'adapter';

  final stdi = profile.stdi;
  final model = stdi == null ? '' : profileSlug(stdi);

  final platform = _platformPart(profile.ble?.platform);
  final parts = [
    name,
    if (model.isNotEmpty) model,
    platform,
    _timestamp(capturedAt),
  ];
  return '${parts.join('_')}.json';
}

/// True when [fileName] follows the rule above: three or four parts split on
/// `_`, the timestamp last, and a `.json` extension.
bool isAdapterProfileFileName(String fileName) =>
    _fileNamePattern.hasMatch(fileName);

/// The platform part of an adapter profile file name, or null when [fileName]
/// does not follow the rule.
String? profileFileNamePlatform(String fileName) {
  final match = _fileNamePattern.firstMatch(fileName);
  return match?.namedGroup('platform');
}

final _fileNamePattern = RegExp(
  r'^[a-z0-9]+(?:-[a-z0-9]+)*'
  r'(?:_[a-z0-9]+(?:-[a-z0-9]+)*)?'
  r'_(?<platform>[A-Za-z]+)'
  r'_\d{8}T\d{4}Z\.json$',
);

/// Platform text with only letters kept, so it cannot break the name.
String _platformPart(String? platform) {
  final letters = (platform ?? '').replaceAll(RegExp(r'[^A-Za-z]'), '');
  return letters.isEmpty ? 'unknown' : letters;
}

String _timestamp(DateTime capturedAt) {
  final t = capturedAt.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  final date =
      '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}';
  return '${date}T${two(t.hour)}${two(t.minute)}Z';
}
