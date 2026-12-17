/// Component control (Mode 08): the result model. Pure Dart.
library;

/// One module's reply to a Mode 08 request.
class ComponentControlResult {
  const ComponentControlResult({
    required this.canId,
    required this.tid,
    required this.bytes,
  });

  /// The responding module's CAN ID, or null when the reply had no CAN header.
  final String? canId;

  /// The control test ID that was requested.
  final int tid;

  /// The reply data after the `48 <tid>` header, not decoded. A positive
  /// reply has the test ID and status bytes the vehicle defines for it.
  final List<int> bytes;

  @override
  String toString() =>
      'ComponentControlResult(${canId ?? '-'}, tid 0x${tid.toRadixString(16).padLeft(2, '0').toUpperCase()}, '
      '${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')})';
}
