/// Oxygen sensor monitoring test results (Mode 05): the model. Pure Dart.
library;

/// One module's raw Mode 05 reply for a test ID.
class O2MonitorResult {
  const O2MonitorResult({
    required this.canId,
    required this.tid,
    required this.bytes,
  });

  /// The responding module's CAN ID, or null when the reply had no CAN header.
  final String? canId;

  /// The test ID that was requested (for example `0x01`).
  final int tid;

  /// The reply data after the `45 <tid>` header, not decoded. The layout and
  /// scaling depend on [tid], so the caller decodes them.
  final List<int> bytes;

  @override
  String toString() =>
      'O2MonitorResult(${canId ?? '-'}, tid 0x${tid.toRadixString(16).padLeft(2, '0').toUpperCase()}, '
      '${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')})';
}
