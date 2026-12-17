import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

Future<(Obd2Client, List<String>)> _client(Map<String, String> replies) async {
  final log = <String>[];
  Future<String> send(String cmd, {Duration? timeout}) async {
    final c = cmd.toUpperCase().replaceAll(' ', '');
    log.add(c);
    if (c.startsWith('08')) return replies[c] ?? 'NO DATA\r\r>';
    return 'OK\r\r>';
  }

  final client = Obd2Client();
  await client.attachTestSession(send);
  return (client, log);
}

void main() {
  group('controlComponent (Mode 08)', () {
    test('without allowDangerous: throws and sends nothing', () async {
      final (client, log) = await _client({});
      await expectLater(
        client.controlComponent(tid: 0x01, allowDangerous: false),
        throwsA(isA<ArgumentError>()),
      );
      expect(log.where((c) => c.startsWith('08')), isEmpty);
    });

    test('sends 08 TID and data, returns the reply after the TID', () async {
      final (client, log) = await _client({
        '0801': '7E8 04 48 01 01 00\r\r>',
      });
      final results = await client.controlComponent(
        tid: 0x01,
        allowDangerous: true,
      );
      expect(log, contains('0801'));
      expect(results.single.canId, '7E8');
      expect(results.single.tid, 0x01);
      expect(results.single.bytes, [0x01, 0x00]);
    });

    test('data bytes follow the TID in the command', () async {
      final (client, log) = await _client({
        '08AA0102': '48 AA 01 02\r\r>',
      });
      final results = await client.controlComponent(
        tid: 0xAA,
        data: [0x01, 0x02],
        allowDangerous: true,
      );
      expect(log, contains('08AA0102'));
      expect(results.single.bytes, [0x01, 0x02]);
    });

    test('NO DATA gives an empty list', () async {
      final (client, _) = await _client({});
      expect(
        await client.controlComponent(tid: 0x01, allowDangerous: true),
        isEmpty,
      );
    });

    test('a data byte outside 0-255 throws before sending', () async {
      final (client, log) = await _client({});
      await expectLater(
        client.controlComponent(
            tid: 0x01, data: [0x100], allowDangerous: true),
        throwsA(isA<RangeError>()),
      );
      expect(log.where((c) => c.startsWith('08')), isEmpty);
    });
  });
}
