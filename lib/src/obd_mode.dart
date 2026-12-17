/// Parsing for OBD-II service replies (Modes 02 to 0A). Pure Dart, no BLE.
///
/// Three reply shapes come back from an ELM327, depending on the headers mode:
/// - headers on, CAN: `<CAN ID> <PCI> <data>` frames, reassembled by
///   [reassembleIsoTp] into one message per responding module.
/// - headers on, KWP (ISO 9141 / 14230): `48 6B <addr>`, the data, then a
///   checksum byte. The header and checksum are stripped.
/// - headers off: bytes only. A line that starts with the response mode byte
///   starts a new reply. Other lines continue the last reply. Without headers,
///   replies from different modules cannot be told apart, so each reply has a
///   null [ModeReply.canId].
library;

import 'obd_isotp.dart';

/// One module's reply to a mode request.
class ModeReply {
  const ModeReply({required this.canId, required this.bytes});

  /// The responding module's CAN ID (for example `7E8`). Null when the reply
  /// had no CAN header (headers off, or KWP).
  final String? canId;

  /// The reply bytes, starting with the response mode byte (for example
  /// `0x43` for a Mode 03 reply).
  final List<int> bytes;

  @override
  String toString() =>
      'ModeReply(${canId ?? '-'}, ${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')})';
}

final _canIdPattern = RegExp(r'^[0-9A-Fa-f]{3}$');
final _pciPattern = RegExp(r'^[0-3][0-9A-Fa-f]$');
final _hexOnly = RegExp(r'^[0-9A-Fa-f]+$');
final _lineNumberPrefix = RegExp(r'^\s*[0-9A-Fa-f]:\s*');

/// True if any line looks like an ELM327 frame with headers on: a 3-digit
/// CAN ID followed by a valid ISO-TP PCI byte (high nibble 0-3). The PCI
/// check keeps a headers-off reply such as `014 49 02 01 ...` out of this path.
bool hasCanHeaders(String raw) {
  return raw.split(RegExp(r'[\r\n]')).any((line) {
    final tokens = line.trim().split(RegExp(r'\s+'));
    return tokens.length >= 3 &&
        _canIdPattern.hasMatch(tokens[0]) &&
        _pciPattern.hasMatch(tokens[1]);
  });
}

/// Bytes of one line of hex, or null if the line is not hex (for example
/// `SEARCHING...`, `NO DATA`, `BUS INIT: ...OK`, or `>`). Spaces are optional,
/// so `43 01 33` and `430133` both parse. A leading `0:` line number is removed.
List<int>? _hexLine(String line) {
  final s = line
      .replaceFirst(_lineNumberPrefix, '')
      .replaceAll(RegExp(r'\s+'), '');
  if (s.isEmpty || s.length.isOdd || !_hexOnly.hasMatch(s)) return null;
  return [
    for (var i = 0; i < s.length; i += 2)
      int.parse(s.substring(i, i + 2), radix: 16),
  ];
}

/// Splits [raw] into one [ModeReply] per responding module, keeping only the
/// replies whose first byte is [responseMode] (for example `0x43` for Mode 03).
///
/// Returns an empty list when the adapter reports no data, so a module that
/// has nothing to report does not throw. Error text (`?`, `NO DATA`,
/// `UNABLE TO CONNECT`) is not parsed here; the caller checks for it.
List<ModeReply> parseModeReplies(String raw, int responseMode) {
  if (hasCanHeaders(raw)) {
    return [
      for (final message in reassembleIsoTp(raw))
        if (message.payload.isNotEmpty && message.payload[0] == responseMode)
          ModeReply(canId: message.canId, bytes: message.payload),
    ];
  }

  final replies = <ModeReply>[];
  List<int>? current;
  for (final line in raw.split(RegExp(r'[\r\n]'))) {
    var bytes = _hexLine(line);
    if (bytes == null || bytes.isEmpty) continue;
    // KWP with headers on: 48 6B <addr> data... checksum.
    if (bytes.length >= 4 && bytes[0] == 0x48 && bytes[1] == 0x6B) {
      bytes = bytes.sublist(3, bytes.length - 1);
      if (bytes.isEmpty) continue;
    }
    if (bytes[0] == responseMode) {
      current = [...bytes];
      replies.add(ModeReply(canId: null, bytes: current));
    } else {
      current?.addAll(bytes);
    }
  }
  return replies;
}
