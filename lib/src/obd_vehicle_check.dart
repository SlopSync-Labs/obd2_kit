/// Whether a vehicle answers through the adapter. See [Obd2Client.checkVehicle].
enum VehicleState {
  /// No answer came in time, so the state is not known.
  unknown,

  /// The adapter answered, but no vehicle ECU replied (car off, unplugged from
  /// the car, or the ECU is not reachable on the bus).
  adapterOnly,

  /// A vehicle ECU answered the `0100` supported-PIDs request.
  vehicleOk,
}

/// The result of [Obd2Client.checkVehicle].
class VehicleCheck {
  const VehicleCheck(this.state, {this.protocol});

  final VehicleState state;

  /// The protocol the adapter settled on, as the raw `ATDPN` reply with the
  /// `>` prompt removed, for example `A3` (ISO 9141-2) or `A6` (CAN 11/500).
  /// Null if the protocol was not read.
  final String? protocol;

  @override
  String toString() => 'VehicleCheck($state, protocol: $protocol)';
}

/// A `0100` data line: optional CAN header (3 hex digits, then a PCI byte
/// with high nibble 0-3, for headers-on replies), then `41 00`.
final _vehicleDataLine = RegExp(r'^(?:[0-9A-F]{3}[0-3][0-9A-F])?4100');

/// Classifies the reply to `0100`. A reply counts as [VehicleState.vehicleOk]
/// only if one line starts with the `41 00` response header, so unrelated
/// text cannot match by accident. Every other reply (`NO DATA`,
/// `UNABLE TO CONNECT`, `BUS INIT: ERROR`, an empty reply, or only
/// `SEARCHING...`) is [VehicleState.adapterOnly].
VehicleState classifyVehicleReply(String raw) {
  for (final line in raw.split(RegExp(r'[\r\n]'))) {
    final cleaned = line
        .toUpperCase()
        .replaceAll('SEARCHING...', '')
        .replaceAll('>', '')
        .replaceAll(RegExp(r'\s+'), '');
    if (_vehicleDataLine.hasMatch(cleaned)) return VehicleState.vehicleOk;
  }
  return VehicleState.adapterOnly;
}

/// Returns the protocol from the raw `ATDPN` reply: the first non-empty line
/// with the `>` prompt removed and surrounding whitespace trimmed. Returns
/// null if nothing is left, for example for a reply of only `  >`.
String? protocolFromReply(String raw) {
  for (final line in raw.replaceAll('>', '').split(RegExp(r'[\r\n]'))) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return null;
}
