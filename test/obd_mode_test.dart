import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/src/obd_mode.dart';

// Mode 03 response mode byte, used in these tests.
const _r = 0x43;

/// KWP (ISO 9141) line with headers on: 48 6B 11, data, checksum.
String _kwpLine(List<int> data) {
  final body = [0x48, 0x6B, 0x11, ...data];
  final checksum = body.fold(0, (a, b) => a + b) & 0xFF;
  return [...body, checksum]
      .map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0'))
      .join(' ');
}

void main() {
  group('parseModeReplies: headers off', () {
    test('one reply per line that starts with the response mode', () {
      final replies = parseModeReplies('43 01 33 00 00 00 00\r\r>', _r);
      expect(replies, hasLength(1));
      expect(replies.single.canId, isNull);
      expect(replies.single.bytes, [0x43, 0x01, 0x33, 0, 0, 0, 0]);
    });

    test('spaces off (ATS0) parses the same', () {
      final replies = parseModeReplies('4301330000\r\r>', _r);
      expect(replies.single.bytes, [0x43, 0x01, 0x33, 0, 0]);
    });

    test('a continuation line joins the reply it follows', () {
      final replies = parseModeReplies('43 01 33 00\r00 00 00\r\r>', _r);
      expect(replies.single.bytes, [0x43, 0x01, 0x33, 0, 0, 0, 0]);
    });

    test('lines from another mode are not replies', () {
      expect(parseModeReplies('41 0C 1A F8\r\r>', _r), isEmpty);
    });
  });

  group('parseModeReplies: headers on, CAN', () {
    test('a single frame from one module', () {
      final replies = parseModeReplies(
        '7E8 06 43 01 33 00 00 00\r\r>',
        _r,
      );
      expect(replies, hasLength(1));
      expect(replies.single.canId, '7E8');
      expect(replies.single.bytes, [0x43, 0x01, 0x33, 0, 0, 0]);
    });

    test('a multi-frame reply is reassembled', () {
      final replies = parseModeReplies(
        '7E8 10 0B 43 02 01 33 00 40\r'
        '7E8 21 35 00 00 00 00\r\r>',
        _r,
      );
      expect(replies.single.canId, '7E8');
      expect(replies.single.bytes,
          [0x43, 0x02, 0x01, 0x33, 0x00, 0x40, 0x35, 0, 0, 0, 0]);
    });

    test('each responding module gets its own reply', () {
      final replies = parseModeReplies(
        '7E8 03 43 01 33\r7E9 03 43 00 00\r\r>',
        _r,
      );
      expect(replies.map((r) => r.canId), ['7E8', '7E9']);
      expect(replies[1].bytes, [0x43, 0x00, 0x00]);
    });

    test('a frame with another response mode is dropped', () {
      final replies = parseModeReplies(
        '7E8 03 7F 03 12\r\r>',
        _r,
      );
      expect(replies, isEmpty);
    });
  });

  group('parseModeReplies: headers on, KWP', () {
    test('strips the 48 6B header and the checksum', () {
      final replies = parseModeReplies(
        '${_kwpLine([0x43, 0x01, 0x33])}\r\r>',
        _r,
      );
      expect(replies, hasLength(1));
      expect(replies.single.canId, isNull);
      expect(replies.single.bytes, [0x43, 0x01, 0x33]);
    });
  });

  group('parseModeReplies: no data and messages', () {
    test('NO DATA gives no replies', () {
      expect(parseModeReplies('NO DATA\r\r>', _r), isEmpty);
    });

    test('SEARCHING... then NO DATA gives no replies', () {
      expect(parseModeReplies('SEARCHING...\rNO DATA\r\r>', _r), isEmpty);
    });

    test('an empty reply gives no replies', () {
      expect(parseModeReplies('', _r), isEmpty);
      expect(parseModeReplies('>', _r), isEmpty);
    });

    test('a rejected command (?) gives no replies', () {
      expect(parseModeReplies('?\r\r>', _r), isEmpty);
    });
  });
}
