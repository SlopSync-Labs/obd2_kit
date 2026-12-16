import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/src/obd_isotp.dart';

void main() {
  // Mode 09 PID 02 reply for VIN YS3ED55E300000000, framed as ISO-TP with
  // headers on: first frame (length 0x17 = 23), then three consecutive frames.
  const vinFrames = '7E8 10 17 49 02 01 00 00 00\r'
      '7E8 21 59 53 33 45 44 35 35\r'
      '7E8 22 45 33 30 30 30 30 30\r'
      '7E8 23 30 30 30\r\r>';

  group('reassembleIsoTp', () {
    test('returns a single frame payload trimmed to its declared length', () {
      const raw = '7E8 03 41 0C 1A 00 00 00\r\r>';
      final messages = reassembleIsoTp(raw);
      expect(messages, hasLength(1));
      expect(messages.single.canId, '7E8');
      expect(messages.single.payload, [0x41, 0x0C, 0x1A]);
    });

    test('reassembles a multi-frame message to its declared length', () {
      final messages = reassembleIsoTp(vinFrames);
      expect(messages, hasLength(1));
      expect(messages.single.payload, hasLength(23));
      expect(messages.single.payload.take(3), [0x49, 0x02, 0x01]);
    });

    test('drops the message when a consecutive frame is missing', () {
      const raw = '7E8 10 17 49 02 01 00 00 00\r'
          '7E8 22 45 33 30 30 30 30 30\r'
          '7E8 23 30 30 30\r\r>';
      expect(reassembleIsoTp(raw), isEmpty);
    });

    test('drops the message when frames arrive out of sequence', () {
      const raw = '7E8 10 17 49 02 01 00 00 00\r'
          '7E8 23 30 30 30\r\r>';
      expect(reassembleIsoTp(raw), isEmpty);
    });

    test('ignores flow control, status text and byte-count lines', () {
      const raw = 'SEARCHING...\r7E0 30 00 00\r014\r\r>';
      expect(reassembleIsoTp(raw), isEmpty);
    });

    test('keeps interleaved frames from two modules separate', () {
      const raw = '7E8 10 17 49 02 01 00 00 00\r'
          '7E9 10 17 49 02 01 00 00 00\r'
          '7E8 21 59 53 33 45 44 35 35\r'
          '7E9 21 59 53 33 45 44 35 35\r'
          '7E8 22 45 33 30 30 30 30 30\r'
          '7E9 22 45 33 30 30 30 30 30\r'
          '7E8 23 30 30 30\r'
          '7E9 23 30 30 30\r\r>';
      final messages = reassembleIsoTp(raw);
      expect(messages.map((m) => m.canId), ['7E8', '7E9']);
      expect(messages.every((m) => m.payload.length == 23), isTrue);
    });
  });
}
