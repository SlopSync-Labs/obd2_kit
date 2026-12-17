import 'package:flutter_test/flutter_test.dart';
import 'package:example/debug_control.dart';

void main() {
  group('isDangerousOperation', () {
    test('clearing stored DTCs is refused without allowDangerous', () {
      expect(isDangerousOperation('Clear stored DTCs'), isTrue);
    });

    test('read functions are not refused', () {
      expect(isDangerousOperation('Read stored DTCs'), isFalse);
      expect(isDangerousOperation('Read VIN'), isFalse);
      expect(isDangerousOperation('Read permanent DTCs'), isFalse);
    });

    test('an unknown name is not treated as dangerous', () {
      expect(isDangerousOperation('Clear stored DTC'), isFalse);
    });
  });
}
