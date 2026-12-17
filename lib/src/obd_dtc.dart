/// Diagnostic trouble codes (DTCs): the model and the 2-byte decoder shared by
/// Modes 03, 07 and 0A. Pure Dart, no BLE.
library;

/// One diagnostic trouble code, in the SAE J2012 form: a system letter then
/// four hex digits, for example `P0300` (random/multiple misfire).
///
/// Letters: `P` powertrain, `C` chassis, `B` body, `U` network.
class Dtc {
  const Dtc(this.code);

  /// The code text, for example `P0300`. Always 5 characters, upper case.
  final String code;

  @override
  bool operator ==(Object other) => other is Dtc && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => code;
}

const _systemLetters = ['P', 'C', 'B', 'U'];

/// Decodes DTCs from consecutive 2-byte pairs, as they appear after the
/// response mode byte in Modes 03, 07 and 0A. The top two bits of the first
/// byte pick the system letter. `00 00` is padding (no code) and is skipped.
/// A trailing odd byte is ignored.
///
/// `03 00` gives `P0300`, `40 35` gives `C0035`, `C1 00` gives `U0100`.
List<Dtc> decodeDtcPairs(List<int> bytes) {
  final codes = <Dtc>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    final a = bytes[i];
    final b = bytes[i + 1];
    if (a == 0 && b == 0) continue;
    final letter = _systemLetters[(a >> 6) & 0x3];
    final digit1 = (a >> 4) & 0x3;
    final digit2 = a & 0xF;
    final digit3 = b >> 4;
    final digit4 = b & 0xF;
    final text = '$letter$digit1'
        '${digit2.toRadixString(16)}'
        '${digit3.toRadixString(16)}'
        '${digit4.toRadixString(16)}';
    codes.add(Dtc(text.toUpperCase()));
  }
  return codes;
}
