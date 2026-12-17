/// Freeze frame data (Mode 02): the model and the decoder for its replies.
/// Pure Dart, no BLE.
library;

import 'obd_mode.dart';
import 'obd_pid.dart';

/// One PID value captured when a fault was stored (Mode 02).
class FreezeFrame {
  const FreezeFrame({
    required this.pid,
    required this.frame,
    required this.canId,
    required this.data,
    this.reading,
  });

  /// The PID that was captured (for example `0x0C` for engine RPM).
  final int pid;

  /// The frame number. `0` is the frame stored with the first fault.
  final int frame;

  /// The responding module's CAN ID, or null when the reply had no CAN header.
  final String? canId;

  /// The raw data bytes after the `42 <pid> <frame>` header.
  final List<int> data;

  /// The decoded value, when [pid] has a decoder in [mode01Pids] and [data]
  /// has enough bytes for it. Null otherwise: use [data] instead.
  final ObdReading? reading;

  @override
  String toString() =>
      'FreezeFrame(pid 0x${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}, '
      'frame $frame, ${reading ?? data})';
}

/// Picks the freeze frame for [pid] and [frame] from the Mode 02 [replies].
///
/// A reply counts only if it echoes both the PID and the frame number. When
/// several modules answer, the first one wins. Returns null if no reply
/// matches (for example `NO DATA`, which the vehicle sends when it has no
/// freeze frame stored).
FreezeFrame? freezeFrameFromReplies(
  List<ModeReply> replies, {
  required int pid,
  required int frame,
}) {
  for (final reply in replies) {
    final b = reply.bytes;
    // b[0] is the response mode (0x42), then the echoed PID and frame.
    if (b.length < 3 || b[1] != pid || b[2] != frame) continue;
    final data = b.sublist(3);
    final def = mode01Pids[pid];
    ObdReading? reading;
    if (def != null && data.length >= def.dataBytes) {
      reading = ObdReading(
        pid: pid,
        name: def.name,
        value: def.decode(data.sublist(0, def.dataBytes)),
        unit: def.unit,
      );
    }
    return FreezeFrame(
      pid: pid,
      frame: frame,
      canId: reply.canId,
      data: data,
      reading: reading,
    );
  }
  return null;
}
