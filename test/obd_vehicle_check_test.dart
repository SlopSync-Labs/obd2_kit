import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

void main() {
  group('classifyVehicleReply', () {
    test('data line with spaces is vehicleOk', () {
      expect(classifyVehicleReply('41 00 BE 3E B8 11\r\n>'),
          VehicleState.vehicleOk);
    });

    test('headerless data line (no spaces) is vehicleOk', () {
      expect(classifyVehicleReply('4100BE3EB811'), VehicleState.vehicleOk);
    });

    test('recorded KWP reply with trailing space is vehicleOk', () {
      expect(classifyVehicleReply('41 00 BE 3F B8 10 \r\r>'),
          VehicleState.vehicleOk);
    });

    test('SEARCHING... before the data is stripped and vehicleOk', () {
      expect(classifyVehicleReply('SEARCHING...\r41 00 BE 3E B8 11\r\n>'),
          VehicleState.vehicleOk);
    });

    test('SEARCHING... on the same line as the data is vehicleOk', () {
      expect(classifyVehicleReply('SEARCHING...41 00 BE 3E B8 11\r\n>'),
          VehicleState.vehicleOk);
    });

    test('headers-on data line (CAN ID and PCI) is vehicleOk', () {
      expect(classifyVehicleReply('7E8 06 41 00 BE 3E B8 11\r\n>'),
          VehicleState.vehicleOk);
    });

    test('NO DATA is adapterOnly', () {
      expect(classifyVehicleReply('NO DATA\r\n>'), VehicleState.adapterOnly);
    });

    test('UNABLE TO CONNECT is adapterOnly', () {
      expect(classifyVehicleReply('UNABLE TO CONNECT\r\n>'),
          VehicleState.adapterOnly);
    });

    test('BUS INIT: ERROR is adapterOnly', () {
      expect(classifyVehicleReply('BUS INIT: ERROR\r\n>'),
          VehicleState.adapterOnly);
    });

    test('empty reply is adapterOnly', () {
      expect(classifyVehicleReply(''), VehicleState.adapterOnly);
      expect(classifyVehicleReply('\r\n>'), VehicleState.adapterOnly);
    });

    test('only SEARCHING... is adapterOnly', () {
      expect(classifyVehicleReply('SEARCHING...\r'), VehicleState.adapterOnly);
    });

    test('a 4100 inside unrelated text does not match', () {
      // Not at the start of a data line, so it is not a `41 00` response.
      expect(classifyVehicleReply('ERR 4100 X\r\n>'), VehicleState.adapterOnly);
    });
  });

  group('protocolFromReply', () {
    test('ATDPN reply A6 gives A6', () {
      expect(protocolFromReply('A6\r\n>'), 'A6');
    });

    test('recorded ATDPN reply A3 gives A3', () {
      expect(protocolFromReply('A3\r\r>'), 'A3');
    });

    test('auto reply A0 gives A0', () {
      expect(protocolFromReply('A0\r\r>'), 'A0');
    });

    test('a lone prompt with spaces gives null', () {
      expect(protocolFromReply('  >'), isNull);
    });

    test('an empty reply gives null', () {
      expect(protocolFromReply(''), isNull);
    });
  });

  group('checkVehicle', () {
    late Obd2Client client;
    late List<String> sent;

    /// Installs a fake adapter. [answer] returns the reply for each command
    /// after the init sequence; it may throw TimeoutException.
    Future<void> attach(
      Future<String> Function(String cmd, Duration? timeout) answer,
    ) async {
      client = Obd2Client();
      sent = [];
      await client.attachTestSession((cmd, {timeout}) async {
        sent.add(cmd);
        // Init and other AT commands get OK, except ATDPN, which the test sets.
        if (cmd.startsWith('AT') && cmd != 'ATDPN') return 'OK\r\r>';
        return answer(cmd, timeout);
      });
      // Only the commands checkVehicle sends are of interest.
      sent.clear();
    }

    test('vehicle answers: vehicleOk with protocol, 0100 sent before ATDPN',
        () async {
      await attach((cmd, _) async {
        if (cmd == '0100') return '41 00 BE 3F B8 10 \r\r>';
        if (cmd == 'ATDPN') return 'A3\r\r>';
        return 'OK\r\r>';
      });

      final result = await client.checkVehicle(retryDelay: Duration.zero);

      expect(result.state, VehicleState.vehicleOk);
      expect(result.protocol, 'A3');
      expect(sent, ['0100', 'ATDPN']);
    });

    test('car off: adapterOnly, protocol still read', () async {
      await attach((cmd, _) async {
        if (cmd == '0100') return 'NO DATA\r\n>';
        return 'A0\r\r>';
      });

      final result = await client.checkVehicle(retryDelay: Duration.zero);

      expect(result.state, VehicleState.adapterOnly);
      expect(result.protocol, 'A0');
    });

    test('0100 timeout gives unknown and does not send ATDPN', () async {
      await attach((cmd, timeout) async {
        if (cmd == '0100') throw TimeoutException('no reply', timeout);
        return 'A3\r\r>';
      });

      final result = await client.checkVehicle(retryDelay: Duration.zero);

      expect(result.state, VehicleState.unknown);
      expect(result.protocol, isNull);
      // ATDPN is skipped: a late 0100 prompt could be read as its reply.
      expect(sent, ['0100']);
    });

    test('ATDPN timeout keeps the classified state and gives null protocol',
        () async {
      await attach((cmd, timeout) async {
        if (cmd == '0100') return '41 00 BE 3F B8 10 \r\r>';
        throw TimeoutException('no reply', timeout);
      });

      final result = await client.checkVehicle(retryDelay: Duration.zero);

      expect(result.state, VehicleState.vehicleOk);
      expect(result.protocol, isNull);
    });

    test('UNABLE TO CONNECT then data: vehicleOk, two 0100 and one ATDPN',
        () async {
      var replies = ['UNABLE TO CONNECT\r\n>', '41 00 BE 3F B8 10 \r\r>'];
      await attach((cmd, _) async {
        if (cmd == '0100') return replies.removeAt(0);
        return 'A3\r\r>';
      });
      final tries = <int>[];

      final result = await client.checkVehicle(
          retryDelay: Duration.zero, onAttempt: tries.add);

      expect(result.state, VehicleState.vehicleOk);
      expect(result.protocol, 'A3');
      expect(tries, [1, 2]);
      expect(sent, ['0100', '0100', 'ATDPN']);
    });

    test('five UNABLE TO CONNECT replies: adapterOnly, five 0100 then ATDPN',
        () async {
      await attach((cmd, _) async {
        if (cmd == '0100') return 'UNABLE TO CONNECT\r\n>';
        return 'A0\r\r>';
      });

      final result = await client.checkVehicle(retryDelay: Duration.zero);

      expect(result.state, VehicleState.adapterOnly);
      expect(result.protocol, 'A0');
      expect(sent, ['0100', '0100', '0100', '0100', '0100', 'ATDPN']);
    });

    test('attempts: 2 gives up after two 0100 tries', () async {
      await attach((cmd, _) async {
        if (cmd == '0100') return 'NO DATA\r\n>';
        return 'A0\r\r>';
      });
      final tries = <int>[];

      final result = await client.checkVehicle(
          attempts: 2, retryDelay: Duration.zero, onAttempt: tries.add);

      expect(result.state, VehicleState.adapterOnly);
      expect(tries, [1, 2]);
    });

    test('timeout on a retry gives unknown and no ATDPN', () async {
      var calls = 0;
      await attach((cmd, timeout) async {
        if (cmd == '0100') {
          calls++;
          if (calls == 1) return 'UNABLE TO CONNECT\r\n>';
          throw TimeoutException('no reply', timeout);
        }
        return 'A3\r\r>';
      });

      final result = await client.checkVehicle(retryDelay: Duration.zero);

      expect(result.state, VehicleState.unknown);
      expect(result.protocol, isNull);
      expect(sent, ['0100', '0100']);
    });

    test('dropped link is rethrown', () async {
      await attach((cmd, _) async {
        throw StateError('link lost');
      });

      expect(client.checkVehicle(), throwsStateError);
    });
  });
}
