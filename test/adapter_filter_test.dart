import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

void main() {
  test('matches by advertised name', () {
    expect(looksLikeObdAdapter('OBDCheck BLE+'), isTrue);
    expect(looksLikeObdAdapter('OBDLink CX'), isTrue);
    expect(looksLikeObdAdapter('veepeak'), isTrue);
    expect(looksLikeObdAdapter('ELM327-v1.5'), isTrue);
  });

  test('matches an OBD serial service when the name is unknown', () {
    expect(looksLikeObdAdapter('', serviceUuids: ['fff0']), isTrue);
    expect(looksLikeObdAdapter('Clone 4', serviceUuids: ['FFE0']), isTrue);
    expect(looksLikeObdAdapter('Unit', serviceUuids: ['18f0']), isTrue);
  });

  test('ignores unrelated devices', () {
    expect(looksLikeObdAdapter('Bose QC45'), isFalse);
    expect(looksLikeObdAdapter('', serviceUuids: ['180d']), isFalse);
    expect(looksLikeObdAdapter(''), isFalse);
  });

  test('ObdTimeout names the command and the limit', () {
    const e = ObdTimeout('0902', Duration(seconds: 3));
    expect(e.toString(), 'ObdTimeout: no reply to 0902 within 3000 ms');
  });
}
