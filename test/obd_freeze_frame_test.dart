import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:obd2_kit/src/obd_freeze_frame.dart';
import 'package:obd2_kit/src/obd_mode.dart';

/// Answers `02 <pid> <frame>` with [replies], keyed by the command sent. Any
/// other command gets `OK`. Missing keys get `NO DATA`.
class _Scripted {
  _Scripted(this.replies);

  final Map<String, String> replies;
  final log = <String>[];

  Future<String> send(String cmd, {Duration? timeout}) async {
    final c = cmd.toUpperCase().replaceAll(' ', '');
    log.add(c);
    if (c.startsWith('02')) return replies[c] ?? 'NO DATA\r\r>';
    return 'OK\r\r>';
  }
}

Future<(Obd2Client, _Scripted)> _client(Map<String, String> replies) async {
  final s = _Scripted(replies);
  final client = Obd2Client();
  await client.attachTestSession(s.send);
  return (client, s);
}

void main() {
  group('freezeFrameFromReplies', () {
    test('matches PID and frame and decodes RPM (PID 0C)', () {
      final replies = [
        const ModeReply(canId: '7E8', bytes: [0x42, 0x0C, 0x00, 0x1A, 0xF8]),
      ];
      final frame = freezeFrameFromReplies(replies, pid: 0x0C, frame: 0);
      expect(frame, isNotNull);
      expect(frame!.canId, '7E8');
      expect(frame.data, [0x1A, 0xF8]);
      expect(frame.reading!.value, 1726); // (0x1A * 256 + 0xF8) / 4
      expect(frame.reading!.unit, 'rpm');
    });

    test('a reply with another PID or frame is not used', () {
      final replies = [
        const ModeReply(canId: null, bytes: [0x42, 0x0D, 0x00, 0x3C]),
        const ModeReply(canId: null, bytes: [0x42, 0x0C, 0x01, 0x1A, 0xF8]),
      ];
      expect(freezeFrameFromReplies(replies, pid: 0x0C, frame: 0), isNull);
    });

    test('PID without a decoder keeps the raw data and no reading', () {
      final replies = [
        const ModeReply(canId: null, bytes: [0x42, 0x99, 0x00, 0xAB]),
      ];
      final frame = freezeFrameFromReplies(replies, pid: 0x99, frame: 0);
      expect(frame!.data, [0xAB]);
      expect(frame.reading, isNull);
    });

    test('short data for a decoded PID gives no reading', () {
      final replies = [
        const ModeReply(canId: null, bytes: [0x42, 0x0C, 0x00, 0x1A]),
      ];
      final frame = freezeFrameFromReplies(replies, pid: 0x0C, frame: 0);
      expect(frame!.data, [0x1A]);
      expect(frame.reading, isNull);
    });

    test('no replies gives null', () {
      expect(freezeFrameFromReplies([], pid: 0x0C, frame: 0), isNull);
    });
  });

  group('readFreezeFrame', () {
    test('sends 02 PID FF and reads 42 replies', () async {
      final (client, s) = await _client({
        '020C00': '7E8 05 42 0C 00 1A F8\r\r>',
      });
      final frame = await client.readFreezeFrame(pid: 0x0C);
      expect(frame!.reading!.value, 1726);
      expect(s.log, contains('020C00'));
    });

    test('frame number is sent as the third byte', () async {
      final (client, s) = await _client({
        '020C02': '7E8 05 42 0C 02 1A F8\r\r>',
      });
      final frame = await client.readFreezeFrame(pid: 0x0C, frame: 2);
      expect(frame!.frame, 2);
      expect(s.log, contains('020C02'));
    });

    test('NO DATA (no freeze frame stored) gives null', () async {
      final (client, _) = await _client({});
      expect(await client.readFreezeFrame(pid: 0x0C), isNull);
    });

    test('pid or frame outside 0-255 throws before sending', () async {
      final (client, s) = await _client({});
      await expectLater(
          client.readFreezeFrame(pid: 0x100), throwsA(isA<RangeError>()));
      await expectLater(client.readFreezeFrame(pid: 0x0C, frame: -1),
          throwsA(isA<RangeError>()));
      expect(s.log.where((c) => c.startsWith('02')), isEmpty);
    });

    test('KWP reply (headers on, 48 6B header and checksum)', () async {
      final (client, _) = await _client({
        '020C00': '48 6B 11 42 0C 00 1A F8 A5\r\r>',
      });
      final frame = await client.readFreezeFrame(pid: 0x0C);
      expect(frame!.reading!.value, 1726);
    });

    test('UNABLE TO CONNECT is retried', () async {
      var calls = 0;
      Future<String> send(String cmd, {Duration? timeout}) async {
        if (cmd.toUpperCase() == '020C00') {
          calls++;
          return calls < 2
              ? 'UNABLE TO CONNECT\r\r>'
              : '7E8 05 42 0C 00 1A F8\r\r>';
        }
        return 'OK\r\r>';
      }

      final client = Obd2Client();
      await client.attachTestSession(send);
      final frame = await client.readFreezeFrame(
        pid: 0x0C,
        retryDelay: Duration.zero,
      );
      expect(frame, isNotNull);
      expect(calls, 2);
    });
  });

  group('readFreezeFrameDtc', () {
    test('decodes the code stored with the freeze frame (PID 02)', () async {
      final (client, _) = await _client({
        '020200': '7E8 05 42 02 00 01 33\r\r>',
      });
      expect(await client.readFreezeFrameDtc(), const Dtc('P0133'));
    });

    test('0000 means no code stored: null', () async {
      final (client, _) = await _client({
        '020200': '7E8 05 42 02 00 00 00\r\r>',
      });
      expect(await client.readFreezeFrameDtc(), isNull);
    });

    test('no freeze frame: null', () async {
      final (client, _) = await _client({});
      expect(await client.readFreezeFrameDtc(), isNull);
    });
  });
}
