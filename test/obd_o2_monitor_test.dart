import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

/// Answers `05 <tid>` with [replies], keyed by command. Others get `OK`.
/// Commands with no key get `NO DATA`.
Future<Obd2Client> _client(Map<String, String> replies, List<String> log) async {
  Future<String> send(String cmd, {Duration? timeout}) async {
    final c = cmd.toUpperCase().replaceAll(' ', '');
    log.add(c);
    if (c.startsWith('05')) return replies[c] ?? 'NO DATA\r\r>';
    return 'OK\r\r>';
  }

  final client = Obd2Client();
  await client.attachTestSession(send);
  return client;
}

void main() {
  group('readO2MonitorResults (Mode 05)', () {
    test('sends 05 with the TID and returns the raw data per reply', () async {
      final log = <String>[];
      final client = await _client({
        '0501': '45 01 80 10 00 9A\r\r>',
      }, log);
      final results = await client.readO2MonitorResults(tid: 0x01);
      expect(log, contains('0501'));
      expect(results, hasLength(1));
      expect(results.single.tid, 0x01);
      expect(results.single.canId, isNull);
      expect(results.single.bytes, [0x80, 0x10, 0x00, 0x9A]);
    });

    test('a reply for another TID is not returned', () async {
      final client = await _client({
        '0501': '45 02 80 10\r\r>',
      }, []);
      expect(await client.readO2MonitorResults(tid: 0x01), isEmpty);
    });

    test('NO DATA gives an empty list (CAN vehicles do not answer Mode 05)',
        () async {
      final client = await _client({}, []);
      expect(await client.readO2MonitorResults(tid: 0x01), isEmpty);
    });

    test('CAN reply keeps the module ID', () async {
      final client = await _client({
        '0501': '7E8 05 45 01 80 10 00\r\r>',
      }, []);
      final results = await client.readO2MonitorResults(tid: 0x01);
      expect(results.single.canId, '7E8');
      expect(results.single.bytes, [0x80, 0x10, 0x00]);
    });

    test('a TID outside 0-255 throws before sending', () async {
      final log = <String>[];
      final client = await _client({}, log);
      await expectLater(
        client.readO2MonitorResults(tid: 0x100),
        throwsA(isA<RangeError>()),
      );
      expect(log.where((c) => c.startsWith('05')), isEmpty);
    });
  });
}
