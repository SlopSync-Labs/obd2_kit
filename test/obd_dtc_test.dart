import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

void main() {
  group('decodeDtcPairs', () {
    test('decodes each system letter from the top two bits', () {
      expect(decodeDtcPairs([0x03, 0x00]), [const Dtc('P0300')]);
      expect(decodeDtcPairs([0x43, 0x35]), [const Dtc('C0335')]);
      expect(decodeDtcPairs([0x83, 0x01]), [const Dtc('B0301')]);
      expect(decodeDtcPairs([0xC1, 0x00]), [const Dtc('U0100')]);
    });

    test('decodes the first digit and the hex digits', () {
      // Bits 5-4 of the first byte are the first digit: 0x13 -> P1...
      expect(decodeDtcPairs([0x13, 0xAB]), [const Dtc('P13AB')]);
      // Second digit from the low nibble of the first byte: 0x0F -> P..F
      expect(decodeDtcPairs([0x0F, 0xFF]), [const Dtc('P0FFF')]);
    });

    test('skips 00 00 padding', () {
      expect(decodeDtcPairs([0x00, 0x00, 0x01, 0x33, 0x00, 0x00]),
          [const Dtc('P0133')]);
    });

    test('returns several codes in order', () {
      expect(
        decodeDtcPairs([0x01, 0x33, 0x40, 0x35, 0xC1, 0x00]),
        [const Dtc('P0133'), const Dtc('C0035'), const Dtc('U0100')],
      );
    });

    test('ignores a trailing odd byte', () {
      expect(decodeDtcPairs([0x03, 0x00, 0x01]), [const Dtc('P0300')]);
    });

    test('empty input gives no codes', () {
      expect(decodeDtcPairs([]), isEmpty);
    });

    test('Dtc compares by code text', () {
      expect(const Dtc('P0300'), decodeDtcPairs([0x03, 0x00]).single);
      expect(const Dtc('P0300').hashCode, const Dtc('P0300').hashCode);
    });
  });
}
