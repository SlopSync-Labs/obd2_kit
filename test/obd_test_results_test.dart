import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:obd2_kit/src/obd_mode.dart';
import 'package:obd2_kit/src/obd_test_results.dart';

void main() {
  group('TestResult.passed', () {
    test('value inside the limits passes, including the edges', () {
      const inside = TestResult(
          canId: null, mid: 1, tid: 1, cid: 1, value: 5, min: 5, max: 10);
      const edge = TestResult(
          canId: null, mid: 1, tid: 1, cid: 1, value: 10, min: 5, max: 10);
      expect(inside.passed, isTrue);
      expect(edge.passed, isTrue);
    });

    test('value outside the limits fails', () {
      const low = TestResult(
          canId: null, mid: 1, tid: 1, cid: 1, value: 4, min: 5, max: 10);
      const high = TestResult(
          canId: null, mid: 1, tid: 1, cid: 1, value: 11, min: 5, max: 10);
      expect(low.passed, isFalse);
      expect(high.passed, isFalse);
    });
  });

  group('testResultsFromReplies', () {
    test('decodes one 8-byte record: TID, CID, value, min, max', () {
      final results = testResultsFromReplies(const [
        ModeReply(canId: '7E8', bytes: [
          0x46, 0x01, // mode, MID
          0x02, 0x03, // TID, CID
          0x01, 0x2C, // value 300
          0x00, 0xC8, // min 200
          0x01, 0x90, // max 400
        ]),
      ], mid: 0x01);
      expect(results, hasLength(1));
      final r = results.single;
      expect(r.canId, '7E8');
      expect(r.tid, 0x02);
      expect(r.cid, 0x03);
      expect(r.value, 300);
      expect(r.min, 200);
      expect(r.max, 400);
      expect(r.passed, isTrue);
    });

    test('several records in one reply', () {
      final results = testResultsFromReplies(const [
        ModeReply(canId: '7E8', bytes: [
          0x46, 0x01,
          0x02, 0x03, 0x00, 0x05, 0x00, 0x01, 0x00, 0x09,
          0x04, 0x05, 0x00, 0x20, 0x00, 0x10, 0x00, 0x30,
        ]),
      ], mid: 0x01);
      expect(results.map((r) => r.tid), [0x02, 0x04]);
      expect(results[1].passed, isTrue);
    });

    test('a reply with another MID is skipped', () {
      final results = testResultsFromReplies(const [
        ModeReply(canId: '7E8', bytes: [
          0x46, 0x02, 0x02, 0x03, 0x00, 0x05, 0x00, 0x01, 0x00, 0x09,
        ]),
      ], mid: 0x01);
      expect(results, isEmpty);
    });

    test('a trailing partial record is ignored', () {
      final results = testResultsFromReplies(const [
        ModeReply(canId: '7E8', bytes: [
          0x46, 0x01, 0x02, 0x03, 0x00, 0x05, 0x00, 0x01, 0x00, 0x09, 0x04,
        ]),
      ], mid: 0x01);
      expect(results, hasLength(1));
    });

    test('no replies gives an empty list', () {
      expect(testResultsFromReplies(const [], mid: 0x01), isEmpty);
    });
  });

  group('readTestResults (Mode 06)', () {
    Future<Obd2Client> client(Map<String, String> replies, List<String> log) async {
      Future<String> send(String cmd, {Duration? timeout}) async {
        final c = cmd.toUpperCase().replaceAll(' ', '');
        log.add(c);
        if (c.startsWith('06')) return replies[c] ?? 'NO DATA\r\r>';
        return 'OK\r\r>';
      }

      final obd = Obd2Client();
      await obd.attachTestSession(send);
      return obd;
    }

    test('sends 06 MID and returns decoded results from a CAN reply', () async {
      final log = <String>[];
      final obd = await client({
        '0601': '7E8 10 0C 46 01 02 03 01 2C 00 C8 01 90\r'
            '7E8 21 00 00 00 00 00 00 00\r\r>',
      }, log);
      final results = await obd.readTestResults(mid: 0x01);
      expect(log, contains('0601'));
      expect(results, hasLength(1));
      expect(results.single.value, 300);
      expect(results.single.passed, isTrue);
    });

    test('NO DATA gives an empty list', () async {
      final obd = await client({}, []);
      expect(await obd.readTestResults(mid: 0x01), isEmpty);
    });

    test('a MID outside 0-255 throws before sending', () async {
      final log = <String>[];
      final obd = await client({}, log);
      await expectLater(
        obd.readTestResults(mid: 0x100),
        throwsA(isA<RangeError>()),
      );
      expect(log.where((c) => c.startsWith('06')), isEmpty);
    });
  });
}
