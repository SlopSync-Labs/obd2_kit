import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

/// Answers `0A` with [replies] in turn (the last repeats) and `OK` to others.
Future<Obd2Client> _client(List<String> replies, List<String> log) async {
  var calls = 0;
  Future<String> send(String cmd, {Duration? timeout}) async {
    final c = cmd.toUpperCase().replaceAll(' ', '');
    log.add(c);
    if (c == '0A') {
      final i = calls < replies.length ? calls : replies.length - 1;
      calls++;
      return replies[i];
    }
    return 'OK\r\r>';
  }

  final client = Obd2Client();
  await client.attachTestSession(send);
  return client;
}

void main() {
  group('readPermanentDtcs (Mode 0A)', () {
    test('sends 0A and reads 4A replies (KWP, no count byte)', () async {
      final log = <String>[];
      final client = await _client(
        ['48 6B 11 4A 01 33 00 00 C3\r\r>'],
        log,
      );
      expect(await client.readPermanentDtcs(retryDelay: Duration.zero),
          [const Dtc('P0133')]);
      expect(log, contains('0A'));
      expect(log, isNot(contains('03')));
    });

    test('a 43 reply is not read as a permanent code', () async {
      final client = await _client(
        ['48 6B 11 43 01 33 00 00 A2\r\r>'],
        [],
      );
      expect(await client.readPermanentDtcs(retryDelay: Duration.zero),
          isEmpty);
    });

    test('CAN: count byte skipped, modules merged, repeats dropped', () async {
      final client = await _client(
        ['7E8 04 4A 01 01 33\r7E9 04 4A 01 03 00\r7E9 04 4A 01 01 33\r\r>'],
        [],
      );
      expect(await client.readPermanentDtcs(), [
        const Dtc('P0133'),
        const Dtc('P0300'),
      ]);
    });

    test('NO DATA gives an empty list (older vehicles do not answer 0A)',
        () async {
      final client = await _client(['NO DATA\r\r>'], []);
      expect(await client.readPermanentDtcs(), isEmpty);
    });

    test('UNABLE TO CONNECT on every try throws', () async {
      final client = await _client(['UNABLE TO CONNECT\r\r>'], []);
      await expectLater(
        client.readPermanentDtcs(attempts: 2, retryDelay: Duration.zero),
        throwsA(isA<StateError>()),
      );
    });
  });
}
