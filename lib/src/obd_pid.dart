/// Decodes a PID's raw data bytes (with the `41 <PID>` header already
/// stripped) into a value in the unit described by [PidDefinition.unit].
typedef PidDecoder = num Function(List<int> data);

/// Describes a single standard (SAE J1979) Mode 01 PID: how many data bytes
/// its response carries and how to decode them into a physical value.
class PidDefinition {
  const PidDefinition({
    required this.pid,
    required this.name,
    required this.dataBytes,
    required this.decode,
    this.unit,
  });

  final int pid;
  final String name;
  final int dataBytes;
  final PidDecoder decode;
  final String? unit;
}

/// A single decoded reading from [PidDefinition].
class ObdReading {
  const ObdReading({
    required this.pid,
    required this.name,
    required this.value,
    this.unit,
  });

  final int pid;
  final String name;
  final num value;
  final String? unit;

  @override
  String toString() =>
      '$name: $value${unit != null ? ' $unit' : ''} (PID 0x${pid.toRadixString(16).padLeft(2, '0').toUpperCase()})';
}

/// Registry of known Mode 01 PID definitions, keyed by PID number.
///
/// This covers the most commonly used standard PIDs — not the full SAE
/// J1979 table. To support another PID, add an entry here with its data
/// byte count and decode formula (see
/// https://python-obd.readthedocs.io/en/latest/Command%20Tables/ for
/// reference); no other code changes are needed — [Obd2Client.readPid] and
/// [Obd2Client.readAllSupportedData] pick up new entries automatically.
final Map<int, PidDefinition> mode01Pids = {
  0x04: PidDefinition(
    pid: 0x04,
    name: 'Engine Load',
    dataBytes: 1,
    unit: '%',
    decode: (d) => d[0] * 100 / 255,
  ),
  0x05: PidDefinition(
    pid: 0x05,
    name: 'Coolant Temperature',
    dataBytes: 1,
    unit: '°C',
    decode: (d) => d[0] - 40,
  ),
  0x06: PidDefinition(
    pid: 0x06,
    name: 'Short Term Fuel Trim (Bank 1)',
    dataBytes: 1,
    unit: '%',
    decode: (d) => (d[0] - 128) * 100 / 128,
  ),
  0x07: PidDefinition(
    pid: 0x07,
    name: 'Long Term Fuel Trim (Bank 1)',
    dataBytes: 1,
    unit: '%',
    decode: (d) => (d[0] - 128) * 100 / 128,
  ),
  0x08: PidDefinition(
    pid: 0x08,
    name: 'Short Term Fuel Trim (Bank 2)',
    dataBytes: 1,
    unit: '%',
    decode: (d) => (d[0] - 128) * 100 / 128,
  ),
  0x09: PidDefinition(
    pid: 0x09,
    name: 'Long Term Fuel Trim (Bank 2)',
    dataBytes: 1,
    unit: '%',
    decode: (d) => (d[0] - 128) * 100 / 128,
  ),
  0x0A: PidDefinition(
    pid: 0x0A,
    name: 'Fuel Pressure',
    dataBytes: 1,
    unit: 'kPa',
    decode: (d) => d[0] * 3,
  ),
  0x0B: PidDefinition(
    pid: 0x0B,
    name: 'Intake Manifold Pressure',
    dataBytes: 1,
    unit: 'kPa',
    decode: (d) => d[0],
  ),
  0x0C: PidDefinition(
    pid: 0x0C,
    name: 'Engine RPM',
    dataBytes: 2,
    unit: 'rpm',
    decode: (d) => ((d[0] * 256) + d[1]) / 4,
  ),
  0x0D: PidDefinition(
    pid: 0x0D,
    name: 'Vehicle Speed',
    dataBytes: 1,
    unit: 'km/h',
    decode: (d) => d[0],
  ),
  0x0E: PidDefinition(
    pid: 0x0E,
    name: 'Timing Advance',
    dataBytes: 1,
    unit: '° before TDC',
    decode: (d) => (d[0] / 2) - 64,
  ),
  0x0F: PidDefinition(
    pid: 0x0F,
    name: 'Intake Air Temperature',
    dataBytes: 1,
    unit: '°C',
    decode: (d) => d[0] - 40,
  ),
  0x10: PidDefinition(
    pid: 0x10,
    name: 'MAF Air Flow Rate',
    dataBytes: 2,
    unit: 'g/s',
    decode: (d) => ((d[0] * 256) + d[1]) / 100,
  ),
  0x11: PidDefinition(
    pid: 0x11,
    name: 'Throttle Position',
    dataBytes: 1,
    unit: '%',
    decode: (d) => d[0] * 100 / 255,
  ),
  0x1F: PidDefinition(
    pid: 0x1F,
    name: 'Run Time Since Engine Start',
    dataBytes: 2,
    unit: 's',
    decode: (d) => (d[0] * 256) + d[1],
  ),
  0x21: PidDefinition(
    pid: 0x21,
    name: 'Distance Traveled With MIL On',
    dataBytes: 2,
    unit: 'km',
    decode: (d) => (d[0] * 256) + d[1],
  ),
  0x2F: PidDefinition(
    pid: 0x2F,
    name: 'Fuel Tank Level Input',
    dataBytes: 1,
    unit: '%',
    decode: (d) => d[0] * 100 / 255,
  ),
  0x31: PidDefinition(
    pid: 0x31,
    name: 'Distance Traveled Since Codes Cleared',
    dataBytes: 2,
    unit: 'km',
    decode: (d) => (d[0] * 256) + d[1],
  ),
  0x33: PidDefinition(
    pid: 0x33,
    name: 'Barometric Pressure',
    dataBytes: 1,
    unit: 'kPa',
    decode: (d) => d[0],
  ),
  0x42: PidDefinition(
    pid: 0x42,
    name: 'Control Module Voltage',
    dataBytes: 2,
    unit: 'V',
    decode: (d) => ((d[0] * 256) + d[1]) / 1000,
  ),
  0x43: PidDefinition(
    pid: 0x43,
    name: 'Absolute Load Value',
    dataBytes: 2,
    unit: '%',
    decode: (d) => ((d[0] * 256) + d[1]) * 100 / 255,
  ),
  0x46: PidDefinition(
    pid: 0x46,
    name: 'Ambient Air Temperature',
    dataBytes: 1,
    unit: '°C',
    decode: (d) => d[0] - 40,
  ),
  0x5C: PidDefinition(
    pid: 0x5C,
    name: 'Engine Oil Temperature',
    dataBytes: 1,
    unit: '°C',
    decode: (d) => d[0] - 40,
  ),
  0x5E: PidDefinition(
    pid: 0x5E,
    name: 'Engine Fuel Rate',
    dataBytes: 2,
    unit: 'L/h',
    decode: (d) => ((d[0] * 256) + d[1]) * 0.05,
  ),
  0xA6: PidDefinition(
    pid: 0xA6,
    name: 'Odometer',
    dataBytes: 4,
    unit: 'km',
    decode: (d) =>
        ((d[0] << 24) | (d[1] << 16) | (d[2] << 8) | d[3]) * 0.1,
  ),
};
