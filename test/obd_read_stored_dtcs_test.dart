import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

/// Scripted adapter. Answers `03` with [replies] in turn (the last one
/// repeats) and every other command with `OK`. Logs each command sent.
class _Scripted {
  _Scripted(this.replies);

  final List<String> replies;
  final log = <String>[];
  int dtcCalls = 0;

  Future<String> send(String cmd, {Duration? timeout}) async {
    final c = cmd.toUpperCase().replaceAll(' ', '');
    log.add(c);
    if (c == '03' || c == '07') {
      final i = dtcCalls < replies.length ? dtcCalls : replies.length - 1;
      dtcCalls++;
      return replies[i];
    }
    return 'OK\r\r>';
  }
}

Future<Obd2Client> _client(_Scripted s) async {
  final client = Obd2Client();
  await client.attachTestSession(s.send);
  return client;
}

void main() {
  group('readStoredDtcs', () {
    test('KWP reply (headers on, no count byte) gives the decoded code', () async {
      // 48 6B 11, data 43 01 33 00 00, checksum. Read without a count byte.
      final s = _Scripted(['48 6B 11 43 01 33 00 00 A2\r\r>']);
      final client = await _client(s);
      final dtcs = await client.readStoredDtcs(retryDelay: Duration.zero);
      expect(dtcs, [const Dtc('P0133')]);
    });

    test('NO DATA gives an empty list', () async {
      final s = _Scripted(['NO DATA\r\r>']);
      final client = await _client(s);
      expect(await client.readStoredDtcs(), isEmpty);
    });

    test('an empty reply after the mode gives an empty list', () async {
      // Headers-off reply with only the mode byte and padding: no codes.
      final s = _Scripted(['43 00 00 00\r\r>']);
      final client = await _client(s);
      expect(await client.readStoredDtcs(), isEmpty);
    });

    test('CAN: count byte is skipped, each module is read', () async {
      // ISO-TP single frames. Count 01, then P0133 from 7E8.
      // Count 01, then P0300 from 7E9.
      final s = _Scripted([
        '7E8 04 43 01 01 33\r7E9 04 43 01 03 00\r\r>',
      ]);
      final client = await _client(s);
      expect(await client.readStoredDtcs(), [
        const Dtc('P0133'),
        const Dtc('P0300'),
      ]);
    });

    test('a code reported by two modules is listed once', () async {
      final s = _Scripted([
        '7E8 04 43 01 01 33\r7E9 04 43 01 01 33\r\r>',
      ]);
      final client = await _client(s);
      expect(await client.readStoredDtcs(), [const Dtc('P0133')]);
    });

    test('sends headers on, spaces on, then 03, then restores modes', () async {
      final s = _Scripted(['NO DATA\r\r>']);
      final client = await _client(s);
      await client.readStoredDtcs();
      final afterInit = s.log.indexOf('ATSP0') + 1;
      expect(s.log.sublist(afterInit), ['ATH1', 'ATS1', '03', 'ATH0', 'ATS1']);
    });

    test('UNABLE TO CONNECT is retried, and onAttempt counts the tries', () async {
      final s = _Scripted([
        'UNABLE TO CONNECT\r\r>',
        'UNABLE TO CONNECT\r\r>',
        '48 6B 11 43 01 33 00 00 A2\r\r>',
      ]);
      final client = await _client(s);
      final tries = <int>[];
      final dtcs = await client.readStoredDtcs(
        retryDelay: Duration.zero,
        onAttempt: tries.add,
      );
      expect(tries, [1, 2, 3]);
      expect(dtcs, [const Dtc('P0133')]);
    });

    test('UNABLE TO CONNECT on every try throws, and modes are restored',
        () async {
      final s = _Scripted(['UNABLE TO CONNECT\r\r>']);
      final client = await _client(s);
      await expectLater(
        client.readStoredDtcs(attempts: 3, retryDelay: Duration.zero),
        throwsA(isA<StateError>()),
      );
      expect(s.dtcCalls, 3);
      expect(s.log.sublist(s.log.length - 2), ['ATH0', 'ATS1']);
    });

    test('a rejected command (?) throws StateError and is not retried',
        () async {
      final s = _Scripted(['?\r\r>']);
      final client = await _client(s);
      await expectLater(
        client.readStoredDtcs(attempts: 5, retryDelay: Duration.zero),
        throwsA(isA<StateError>()),
      );
      expect(s.dtcCalls, 1);
    });

    test('a timeout propagates and is not retried', () async {
      var calls = 0;
      Future<String> send(String cmd, {Duration? timeout}) async {
        if (cmd.toUpperCase() == '03') {
          calls++;
          throw TimeoutException('no answer', timeout);
        }
        return 'OK\r\r>';
      }

      final client = Obd2Client();
      await client.attachTestSession(send);
      await expectLater(
        client.readStoredDtcs(retryDelay: Duration.zero),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 1);
    });
  });

  group('readPendingDtcs (Mode 07)', () {
    test('sends 07 and reads 47 replies (KWP, no count byte)', () async {
      final s = _Scripted(['48 6B 11 47 01 33 00 00 B2\r\r>']);
      final client = await _client(s);
      expect(await client.readPendingDtcs(retryDelay: Duration.zero),
          [const Dtc('P0133')]);
      expect(s.log, contains('07'));
      expect(s.log, isNot(contains('03')));
    });

    test('a 43 reply is not read as a pending code', () async {
      final s = _Scripted(['48 6B 11 43 01 33 00 00 A2\r\r>']);
      final client = await _client(s);
      expect(await client.readPendingDtcs(retryDelay: Duration.zero), isEmpty);
    });

    test('CAN: count byte skipped, modules merged', () async {
      final s = _Scripted([
        '7E8 04 47 01 01 33\r7E9 04 47 01 03 00\r\r>',
      ]);
      final client = await _client(s);
      expect(await client.readPendingDtcs(), [
        const Dtc('P0133'),
        const Dtc('P0300'),
      ]);
    });

    test('NO DATA gives an empty list', () async {
      final s = _Scripted(['NO DATA\r\r>']);
      final client = await _client(s);
      expect(await client.readPendingDtcs(), isEmpty);
    });

    test('UNABLE TO CONNECT on every try throws', () async {
      final s = _Scripted(['UNABLE TO CONNECT\r\r>']);
      final client = await _client(s);
      await expectLater(
        client.readPendingDtcs(attempts: 2, retryDelay: Duration.zero),
        throwsA(isA<StateError>()),
      );
    });
  });
}
