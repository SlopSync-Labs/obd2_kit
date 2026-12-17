import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';

const _vin = '1G1YZ23J289900001';

/// A recorded-style vPIC reply (fields trimmed to the ones the library reads).
String _vpicJson({
  String make = 'CHEVROLET',
  String model = 'Corvette',
  String errorCode = '0',
  String errorText = '0 - VIN decoded clean. Check Digit (9th position) is correct',
  String? trim = '3LT',
}) {
  return jsonEncode({
    'Count': 1,
    'Message': 'Results returned successfully',
    'Results': [
      {
        'ErrorCode': errorCode,
        'ErrorText': errorText,
        'Make': make,
        'Model': model,
        'ModelYear': '2009',
        'Trim': trim,
        'BodyClass': 'Coupe',
        'EngineModel': 'LS3',
        'DisplacementL': '6.2',
        'EngineCylinders': '8',
        'FuelTypePrimary': 'Gasoline',
        'PlantCountry': 'UNITED STATES (USA)',
        'VIN': _vin,
      }
    ],
  });
}

VinFetch _reply(int status, String body) =>
    (Uri url) async => (status: status, body: body);

VinFetch _throws(Object error) => (Uri url) async => throw error;

/// Records each URL requested and answers with [body] at status 200.
class _Recorder {
  final List<Uri> urls = [];

  VinFetch fetch(String body) => (Uri url) async {
        urls.add(url);
        return (status: 200, body: body);
      };
}

void main() {
  group('isLookupVin', () {
    test('accepts a 17-character VIN with no I, O or Q', () {
      expect(isLookupVin(_vin), isTrue);
      expect(isLookupVin('YS3ED55E300000000'), isTrue);
    });

    test('rejects I, O and Q', () {
      expect(isLookupVin('1G1YZ23I289900001'), isFalse);
      expect(isLookupVin('1G1YZ23O289900001'), isFalse);
      expect(isLookupVin('1G1YZ23Q289900001'), isFalse);
    });

    test('rejects wrong lengths', () {
      expect(isLookupVin(''), isFalse);
      expect(isLookupVin('1G1YZ23J28990000'), isFalse);
      expect(isLookupVin('1G1YZ23J2899000012'), isFalse);
    });

    test('rejects lowercase and padded values without normalising them', () {
      expect(isLookupVin(_vin.toLowerCase()), isFalse);
      expect(isLookupVin(' $_vin'), isFalse);
      expect(isLookupVin('$_vin '), isFalse);
    });

    test('rejects punctuation and separators', () {
      expect(isLookupVin('1G1YZ23J-89900001'), isFalse);
      expect(isLookupVin('1G1YZ23J2899000/1'), isFalse);
    });
  });

  group('decodeVinOnline', () {
    test('parses a recorded vPIC reply into every field', () async {
      final decoded = await decodeVinOnline(_vin, fetch: _reply(200, _vpicJson()));
      expect(decoded.make, 'CHEVROLET');
      expect(decoded.model, 'Corvette');
      expect(decoded.modelYear, '2009');
      expect(decoded.trim, '3LT');
      expect(decoded.bodyClass, 'Coupe');
      expect(decoded.engineModel, 'LS3');
      expect(decoded.displacementL, '6.2');
      expect(decoded.engineCylinders, '8');
      expect(decoded.fuelTypePrimary, 'Gasoline');
      expect(decoded.plantCountry, 'UNITED STATES (USA)');
    });

    test('turns empty and whitespace fields into null', () async {
      final body = jsonEncode({
        'Results': [
          {
            'ErrorCode': '0',
            'Make': 'FORD',
            'Model': '  ',
            'ModelYear': '',
            'Trim': '',
            'BodyClass': '   ',
            'EngineModel': null,
          }
        ],
      });
      final decoded = await decodeVinOnline(_vin, fetch: _reply(200, body));
      expect(decoded.make, 'FORD');
      expect(decoded.model, isNull);
      expect(decoded.modelYear, isNull);
      expect(decoded.trim, isNull);
      expect(decoded.bodyClass, isNull);
      expect(decoded.engineModel, isNull);
    });

    test('a non-zero ErrorCode with no make or model says it could not decode',
        () async {
      final body = _vpicJson(
        make: '',
        model: '',
        errorCode: '6',
        errorText: '6 - Incomplete VIN',
      );
      await expectLater(
        decodeVinOnline(_vin, fetch: _reply(200, body)),
        throwsA(isA<VinDecodeException>()
            .having((e) => e.message, 'message', 'could not decode this VIN')),
      );
    });

    test('a non-zero ErrorCode that still has a make decodes', () async {
      final body = _vpicJson(errorCode: '1,8', errorText: 'partial check digit');
      final decoded = await decodeVinOnline(_vin, fetch: _reply(200, body));
      expect(decoded.make, 'CHEVROLET');
    });

    test('bad JSON gives a short message without the body', () async {
      const body = '<html>secret-body-text</html>';
      await expectLater(
        decodeVinOnline(_vin, fetch: _reply(200, body)),
        throwsA(isA<VinDecodeException>().having(
            (e) => e.message, 'message', isNot(contains('secret-body-text')))),
      );
      await expectLater(
        decodeVinOnline(_vin, fetch: _reply(200, body)),
        throwsA(isA<VinDecodeException>()
            .having((e) => e.message, 'message', 'NHTSA reply was not valid JSON')),
      );
    });

    test('a non-200 status gives a short message without the body', () async {
      await expectLater(
        decodeVinOnline(_vin, fetch: _reply(503, 'maintenance page')),
        throwsA(isA<VinDecodeException>()
            .having((e) => e.message, 'message', 'NHTSA returned HTTP 503')),
      );
    });

    test('a reply with no Results gives a short message', () async {
      await expectLater(
        decodeVinOnline(_vin, fetch: _reply(200, '{"Count":0}')),
        throwsA(isA<VinDecodeException>()
            .having((e) => e.message, 'message', 'NHTSA reply had no results')),
      );
      await expectLater(
        decodeVinOnline(_vin, fetch: _reply(200, '{"Results":[]}')),
        throwsA(isA<VinDecodeException>()
            .having((e) => e.message, 'message', 'NHTSA reply had no results')),
      );
    });

    test('a reply that is not a JSON object gives a short message', () async {
      await expectLater(
        decodeVinOnline(_vin, fetch: _reply(200, '[1,2,3]')),
        throwsA(isA<VinDecodeException>().having((e) => e.message, 'message',
            'NHTSA reply had an unexpected shape')),
      );
    });

    test('a timeout gives a short message', () async {
      await expectLater(
        decodeVinOnline(_vin, fetch: _throws(TimeoutException('slow'))),
        throwsA(isA<VinDecodeException>()
            .having((e) => e.message, 'message', 'NHTSA did not answer in time')),
      );
    });

    test('offline gives a short message', () async {
      await expectLater(
        decodeVinOnline(_vin,
            fetch: _throws(const SocketException('Failed host lookup'))),
        throwsA(isA<VinDecodeException>().having((e) => e.message, 'message',
            'no network connection to NHTSA')),
      );
    });

    test('the request URL carries only the VIN and format=json', () async {
      final recorder = _Recorder();
      await decodeVinOnline(_vin, fetch: recorder.fetch(_vpicJson()));
      final seen = recorder.urls.single;
      expect(seen.scheme, 'https');
      expect(seen.host, 'vpic.nhtsa.dot.gov');
      expect(seen.path, '/api/vehicles/DecodeVinValues/$_vin');
      expect(seen.queryParameters, {'format': 'json'});
      expect(seen.toString(),
          'https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValues/$_vin?format=json');
    });

    test('an invalid VIN throws before any request is made', () async {
      final recorder = _Recorder();
      await expectLater(
        decodeVinOnline('1G1YZ23I289900001', fetch: recorder.fetch(_vpicJson())),
        throwsArgumentError,
      );
      expect(recorder.urls, isEmpty);
    });
  });
}
