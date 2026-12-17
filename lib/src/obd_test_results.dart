/// On-board monitoring test results (Mode 06): the model and the decoder for
/// its replies. Pure Dart, no BLE.
library;

import 'obd_mode.dart';

/// One on-board test result (Mode 06, CAN). Values are raw, not scaled.
class TestResult {
  const TestResult({
    required this.canId,
    required this.mid,
    required this.tid,
    required this.cid,
    required this.value,
    required this.min,
    required this.max,
  });

  /// The responding module's CAN ID, or null when the reply had no CAN header.
  final String? canId;

  /// The monitor ID that was requested.
  final int mid;

  /// The test ID that reported this result.
  final int tid;

  /// The component ID (the monitored component, scaling depends on it).
  final int cid;

  /// The raw test value.
  final int value;

  /// The raw lower limit.
  final int min;

  /// The raw upper limit.
  final int max;

  /// True if [value] is within [min] and [max] (inclusive). The raw values
  /// share one scaling, so the comparison holds without applying it.
  bool get passed => value >= min && value <= max;

  @override
  String toString() =>
      'TestResult(${canId ?? '-'}, tid 0x${_hex(tid)}, cid 0x${_hex(cid)}, '
      'value $value, limits $min-$max, ${passed ? 'pass' : 'fail'})';
}

String _hex(int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase();

/// Bytes per test record after the `46 <mid>` header: TID, CID, then value,
/// min and max as 16-bit big-endian words.
const _recordLength = 8;

/// Decodes the Mode 06 [replies] for [mid]. A reply whose echoed MID differs
/// is skipped. A trailing partial record is ignored.
List<TestResult> testResultsFromReplies(
  List<ModeReply> replies, {
  required int mid,
}) {
  final results = <TestResult>[];
  for (final reply in replies) {
    final b = reply.bytes;
    if (b.length < 2 || b[1] != mid) continue;
    final body = b.sublist(2);
    for (var i = 0; i + _recordLength <= body.length; i += _recordLength) {
      final r = body.sublist(i, i + _recordLength);
      int word(int at) => (r[at] << 8) | r[at + 1];
      results.add(TestResult(
        canId: reply.canId,
        mid: mid,
        tid: r[0],
        cid: r[1],
        value: word(2),
        min: word(4),
        max: word(6),
      ));
    }
  }
  return results;
}
