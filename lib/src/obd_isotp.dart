/// ISO 15765-2 (ISO-TP) reassembly for ELM327 replies printed with headers on
/// (`ATH1`). Each frame is `<CAN ID> <PCI> <data...>`. The high nibble of the
/// PCI byte gives the frame type: 0 = single, 1 = first, 2 = consecutive,
/// 3 = flow control (ignored here).
library;

/// One complete ISO-TP message from a single module.
class IsoTpMessage {
  const IsoTpMessage(this.canId, this.payload);

  /// The responding module's CAN ID, for example `7E8`.
  final String canId;

  /// The payload, trimmed to the length the first frame declared.
  final List<int> payload;
}

final _canIdPattern = RegExp(r'^[0-9A-Fa-f]{3}$');
final _hexBytePattern = RegExp(r'^[0-9A-Fa-f]{2}$');

class _Partial {
  _Partial(this.length, this.data);

  final int length;
  final List<int> data;

  /// Sequence number the next consecutive frame must carry (mod 16).
  int nextSeq = 1;
}

/// Reassembles ISO-TP messages from [raw]. Returns the completed messages in
/// the order they finished.
///
/// A module whose frame is out of sequence loses its partial message, so a
/// dropped frame yields no message rather than a truncated one. Lines that are
/// not frames (`SEARCHING...`, `NO DATA`, the ELM327 byte-count line, `0:`
/// line prefixes) are ignored.
List<IsoTpMessage> reassembleIsoTp(String raw) {
  final partials = <String, _Partial>{};
  final messages = <IsoTpMessage>[];

  void emitIfComplete(String canId, _Partial partial) {
    if (partial.data.length >= partial.length) {
      partials.remove(canId);
      messages.add(
        IsoTpMessage(canId, partial.data.sublist(0, partial.length)),
      );
    }
  }

  for (final line in raw.split(RegExp(r'[\r\n]'))) {
    final tokens = line
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    while (tokens.isNotEmpty && tokens.first.endsWith(':')) {
      tokens.removeAt(0);
    }
    // A lone token is the ELM327 byte-count line (e.g. `014`), not a frame.
    if (tokens.length < 2) continue;

    final canId =
        _canIdPattern.hasMatch(tokens.first) ? tokens.removeAt(0) : '';
    if (!tokens.every(_hexBytePattern.hasMatch)) continue;
    final bytes = [for (final t in tokens) int.parse(t, radix: 16)];

    final pci = bytes[0] >> 4;
    if (pci == 0) {
      // Single frame: low nibble is the payload length.
      partials.remove(canId);
      final length = bytes[0] & 0x0F;
      if (length > 0 && bytes.length > length) {
        messages.add(IsoTpMessage(canId, bytes.sublist(1, 1 + length)));
      }
    } else if (pci == 1) {
      // First frame: 12-bit length, then up to 6 data bytes.
      if (bytes.length < 2) {
        partials.remove(canId);
        continue;
      }
      final length = ((bytes[0] & 0x0F) << 8) | bytes[1];
      final partial = _Partial(length, bytes.sublist(2));
      partials[canId] = partial;
      emitIfComplete(canId, partial);
    } else if (pci == 2) {
      // Consecutive frame: must follow a first frame, in sequence.
      final partial = partials[canId];
      if (partial == null) continue;
      final seq = bytes[0] & 0x0F;
      if (seq != partial.nextSeq) {
        partials.remove(canId);
        continue;
      }
      partial.data.addAll(bytes.sublist(1));
      partial.nextSeq = (seq + 1) & 0x0F;
      emitIfComplete(canId, partial);
    }
    // PCI 3 (flow control) and anything else is ignored.
  }
  return messages;
}
