import 'obd_adapter_profile.dart';

final RegExp _voltage = RegExp(
  r'^(?:ATRV\s+)?(\d+(?:\.\d+)?)\s*V?$',
  caseSensitive: false,
);

/// Reads the battery voltage (volts) from an `ATRV` reply such as `12.6V`,
/// `12.6` or `14.5V\r\r>`. Returns null for anything else (`?`, `NO DATA`,
/// empty text, or other words).
double? parseBatteryVoltage(String raw) {
  final cleaned = cleanProfileReply(raw);
  if (cleaned == null) return null;
  final match = _voltage.firstMatch(cleaned);
  if (match == null) return null;
  return double.tryParse(match.group(1)!);
}
