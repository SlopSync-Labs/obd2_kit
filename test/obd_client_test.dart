import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/src/obd_client.dart';
import 'package:obd2_kit/src/obd_pid.dart';

void main() {
  late Obd2Client client;

  setUp(() {
    client = Obd2Client();
  });

  tearDown(() {
    client.dispose();
  });

  group('parseVinResponse', () {
    // VIN "1FMCU04G3BU937037" as hex ASCII bytes, prefixed with the 49 02 01
    // response header, split across lines the way a real ELM327 sends them.
    const rawResponse =
        '014\r49 02 01 31 46 4D 43\r55 30 34 47 33 42 55 39\r33 37 30 33 37\r\r>';

    test('parses a well-formed multi-line response', () {
      expect(client.parseVinResponse(rawResponse), '1FMCU04G3BU937037');
    });

    test('handles extra whitespace and line breaks', () {
      const raw =
          '  014 \r\n 49  02  01   31 46 4D 43 \r\n 55 30 34 47 33 42 55 39 \r\n 33 37 30 33 37  \r\n\r\n>  ';
      expect(client.parseVinResponse(raw), '1FMCU04G3BU937037');
    });

    test('parses a response given as a single line', () {
      const raw = '014 49 02 01 31 46 4D 43 55 30 34 47 33 42 55 39 33 37 30 33 37 >';
      expect(client.parseVinResponse(raw), '1FMCU04G3BU937037');
    });

    test('parses a reply where every frame repeats the 49 02 header', () {
      // Captured from a real adapter (Read VIN on a Pixel, debug log). Each
      // line starts with 49 02 <frame no.>; only the first carries the padding
      // bytes 00 00 00 before the first VIN character.
      const raw = 'SEARCHING...\r'
          '49 02 01 00 00 00 59 \r'
          '49 02 02 53 33 45 44 \r'
          '49 02 03 35 35 45 33 \r'
          '49 02 04 30 30 30 30 \r'
          '49 02 05 30 30 30 30 \r\r>';
      expect(client.parseVinResponse(raw), 'YS3ED55E300000000');
    });

    test('parses a headers-on (ATH1) ISO-TP reply', () {
      // Same VIN as the captured headers-off reply, framed as ISO-TP.
      const raw = '7E8 10 17 49 02 01 00 00 00\r'
          '7E8 21 59 53 33 45 44 35 35\r'
          '7E8 22 45 33 30 30 30 30 30\r'
          '7E8 23 30 30 30\r\r>';
      expect(client.parseVinResponse(raw), 'YS3ED55E300000000');
    });

    test('parses a headers-on KWP (48 6B 11) reply captured from a car', () {
      // Captured from a real vehicle with ATH1 on. This car uses ISO 9141/KWP
      // framing (48 6B <addr> header, checksum last), not CAN, so there are
      // no ISO-TP PCI bytes.
      const raw = 'SEARCHING...\r'
          '48 6B 11 49 02 01 00 00 00 59 69 \r'
          '48 6B 11 49 02 02 53 33 45 44 20 \r'
          '48 6B 11 49 02 03 35 35 45 33 F4 \r'
          '48 6B 11 49 02 04 30 30 30 30 D3 \r'
          '48 6B 11 49 02 05 30 30 30 30 D4 \r\r>';
      expect(client.parseVinResponse(raw), 'YS3ED55E300000000');
    });

    test('returns null for a headers-on reply missing a frame', () {
      const raw = '7E8 10 17 49 02 01 00 00 00\r'
          '7E8 22 45 33 30 30 30 30 30\r'
          '7E8 23 30 30 30\r\r>';
      expect(client.parseVinResponse(raw), isNull);
    });

    test('returns null when two modules report different VINs', () {
      const raw = '7E8 10 17 49 02 01 00 00 00\r'
          '7E8 21 59 53 33 45 44 35 35\r'
          '7E8 22 45 33 30 30 30 30 30\r'
          '7E8 23 30 30 30\r'
          '7E9 10 17 49 02 01 00 00 00\r'
          '7E9 21 59 53 33 45 44 35 35\r'
          '7E9 22 45 33 30 30 30 30 30\r'
          '7E9 23 30 30 31\r\r>';
      expect(client.parseVinResponse(raw), isNull);
    });

    test('returns null when no VIN header is present', () {
      const raw = 'NO DATA\r\r>';
      expect(client.parseVinResponse(raw), isNull);
    });

    test('returns null for a short/garbage response', () {
      const raw = '7F 09 12\r\r>';
      expect(client.parseVinResponse(raw), isNull);
    });
  });

  group('parseMileageResponse', () {
    // 0x0012D687 tenths-of-a-km == 123456.7 km, per the 41 A6 header.
    const rawResponse = '014\r41 A6 00 12 D6 87\r\r>';

    test('parses a well-formed response', () {
      expect(client.parseMileageResponse(rawResponse), closeTo(123456.7, 0.001));
    });

    test('handles extra whitespace and line breaks', () {
      const raw = '  014 \r\n 41  A6  00 12 D6 87 \r\n\r\n>  ';
      expect(client.parseMileageResponse(raw), closeTo(123456.7, 0.001));
    });

    test('returns null when no odometer header is present', () {
      const raw = 'NO DATA\r\r>';
      expect(client.parseMileageResponse(raw), isNull);
    });

    test('returns null when data bytes are truncated', () {
      const raw = '41 A6 00 12\r\r>';
      expect(client.parseMileageResponse(raw), isNull);
    });
  });

  group('parseSupportedPidsResponse', () {
    // Bank 1 (basePid 0x00): "BE 3E B8 11" bitmask decodes to PIDs
    // {1,3,4,5,6,7,11,12,13,14,15,17,19,20,21,28,32}, with bit for PID 0x20
    // (32) set — indicating a further bank (0x21-0x40) is available.
    const rawResponse = '014\r41 00 BE 3E B8 11\r\r>';

    test('parses a well-formed bank-1 response', () {
      final supported = client.parseSupportedPidsResponse(rawResponse, 0x00);
      expect(
        supported,
        {1, 3, 4, 5, 6, 7, 11, 12, 13, 14, 15, 17, 19, 20, 21, 28, 32},
      );
    });

    test('continuation bit signals a further bank is available', () {
      final supported = client.parseSupportedPidsResponse(rawResponse, 0x00);
      expect(supported!.contains(0x20), isTrue);
    });

    test('returns null when the header for the requested bank is absent', () {
      // Header is for bank 0x00, but we ask for bank 0x20.
      final supported = client.parseSupportedPidsResponse(rawResponse, 0x20);
      expect(supported, isNull);
    });

    test('returns null when data bytes are truncated', () {
      const raw = '41 00 BE 3E\r\r>';
      expect(client.parseSupportedPidsResponse(raw, 0x00), isNull);
    });
  });

  group('findSupportedPidsHeader', () {
    test('finds the 41 <basePid> header index', () {
      final bytes = [0x01, 0x04, 0x41, 0x20, 0x00, 0x12];
      expect(client.findSupportedPidsHeader(bytes, 0x20), 2);
    });

    test('returns -1 when header is absent', () {
      final bytes = [0x01, 0x04, 0x41, 0x00, 0x12];
      expect(client.findSupportedPidsHeader(bytes, 0x20), -1);
    });
  });

  group('parsePidResponse', () {
    test('parses RPM (2-byte PID)', () {
      // 0x1AF8 / 4 = 1726 rpm
      const raw = '41 0C 1A F8\r\r>';
      final reading = client.parsePidResponse(raw, mode01Pids[0x0C]!);
      expect(reading, isNotNull);
      expect(reading!.value, 1726);
      expect(reading.unit, 'rpm');
      expect(reading.name, 'Engine RPM');
    });

    test('parses Coolant Temperature (1-byte PID)', () {
      // 0x5A - 40 = 50 degC
      const raw = '41 05 5A\r\r>';
      final reading = client.parsePidResponse(raw, mode01Pids[0x05]!);
      expect(reading!.value, 50);
      expect(reading.unit, '°C');
    });

    test('returns null when the header is absent', () {
      const raw = 'NO DATA\r\r>';
      expect(client.parsePidResponse(raw, mode01Pids[0x0C]!), isNull);
    });

    test('returns null when data bytes are truncated', () {
      const raw = '41 0C 1A\r\r>';
      expect(client.parsePidResponse(raw, mode01Pids[0x0C]!), isNull);
    });
  });

  group('mode01Pids registry', () {
    test('every definition decodes its own dataBytes without throwing', () {
      for (final def in mode01Pids.values) {
        final data = List<int>.filled(def.dataBytes, 0x10);
        expect(() => def.decode(data), returnsNormally, reason: def.name);
      }
    });
  });

  group('findMileageHeader', () {
    test('finds the 41 A6 header index', () {
      final bytes = [0x01, 0x04, 0x41, 0xA6, 0x00, 0x12];
      expect(client.findMileageHeader(bytes), 2);
    });

    test('returns -1 when header is absent', () {
      final bytes = [0x01, 0x04, 0x7F, 0x01, 0x12];
      expect(client.findMileageHeader(bytes), -1);
    });
  });

  group('findVinHeader', () {
    test('finds the 49 02 01 header index', () {
      final bytes = [0x01, 0x04, 0x49, 0x02, 0x01, 0x31, 0x47];
      expect(client.findVinHeader(bytes), 2);
    });

    test('returns -1 when header is absent', () {
      final bytes = [0x01, 0x04, 0x7F, 0x09, 0x12];
      expect(client.findVinHeader(bytes), -1);
    });
  });
}
