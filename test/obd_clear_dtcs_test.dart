import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

/// Answers `04` with [replies] in turn (the last repeats) and `OK` to others.
class _Scripted {
  _Scripted(this.replies);

  final List<String> replies;
  final log = <String>[];
  int clearCalls = 0;

  Future<String> send(String cmd, {Duration? timeout}) async {
    final c = cmd.toUpperCase().replaceAll(' ', '');
    log.add(c);
    if (c == '04') {
      final i = clearCalls < replies.length ? clearCalls : replies.length - 1;
      clearCalls++;
      return replies[i];
    }
    return 'OK\r\r>';
  }
}

Future<(Obd2Client, _Scripted)> _client(List<String> replies) async {
  final s = _Scripted(replies);
  final client = Obd2Client();
  await client.attachTestSession(s.send);
  return (client, s);
}

void main() {
  group('clearDtcs (Mode 04)', () {
    test('without confirm: throws ArgumentError and sends nothing', () async {
      final (client, s) = await _client(['44\r\r>']);
      await expectLater(client.clearDtcs(), throwsA(isA<ArgumentError>()));
      expect(s.clearCalls, 0);
      expect(s.log, isNot(contains('04')));
    });

    test('confirm: true sends 04 and counts acknowledging modules', () async {
      final (client, s) = await _client([
        '7E8 01 44\r7E9 01 44\r\r>',
      ]);
      expect(await client.clearDtcs(confirm: true), 2);
      expect(s.clearCalls, 1);
    });

    test('a module that does not acknowledge is not counted', () async {
      final (client, _) = await _client(['7E8 01 44\r\r>']);
      expect(await client.clearDtcs(confirm: true), 1);
    });

    test('NO DATA gives zero: nothing was confirmed as cleared', () async {
      final (client, _) = await _client(['NO DATA\r\r>']);
      expect(await client.clearDtcs(confirm: true), 0);
    });

    test('KWP acknowledgement (headers on, 48 6B header and checksum)',
        () async {
      final (client, _) = await _client(['48 6B 11 44 A8\r\r>']);
      expect(await client.clearDtcs(confirm: true), 1);
    });

    test('sends headers on, 04, then restores the modes', () async {
      final (client, s) = await _client(['NO DATA\r\r>']);
      await client.clearDtcs(confirm: true);
      final afterInit = s.log.indexOf('ATSP0') + 1;
      expect(s.log.sublist(afterInit), ['ATH1', 'ATS1', '04', 'ATH0', 'ATS1']);
    });

    test('UNABLE TO CONNECT is retried; the clear then runs once answered',
        () async {
      final (client, s) = await _client([
        'UNABLE TO CONNECT\r\r>',
        '7E8 01 44\r\r>',
      ]);
      final tries = <int>[];
      expect(
        await client.clearDtcs(
          confirm: true,
          retryDelay: Duration.zero,
          onAttempt: tries.add,
        ),
        1,
      );
      expect(tries, [1, 2]);
      expect(s.clearCalls, 2);
    });

    test('a rejected command (?) throws StateError and is not retried',
        () async {
      final (client, s) = await _client(['?\r\r>']);
      await expectLater(
        client.clearDtcs(confirm: true, attempts: 5, retryDelay: Duration.zero),
        throwsA(isA<StateError>()),
      );
      expect(s.clearCalls, 1);
    });
  });
}
