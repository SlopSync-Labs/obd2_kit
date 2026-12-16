/// Names and advertised services that identify an ELM327-style OBD-II adapter.
/// Names are not reliable (clones, renamed units), so a known serial service
/// is also accepted.
bool looksLikeObdAdapter(String name, {List<String> serviceUuids = const []}) {
  final n = name.toLowerCase();
  if (n.contains('obd') || n.contains('veepeak') || n.contains('elm327')) {
    return true;
  }
  return serviceUuids.any((u) => obdServiceUuids.contains(u.toLowerCase()));
}

/// Serial services advertised by OBD adapters: 0xFFF0 (most ELM327 clones),
/// 0xFFE0 (HM-10 style modules) and 0x18F0 (some OBDLink and other units).
const obdServiceUuids = {'fff0', 'ffe0', '18f0'};
