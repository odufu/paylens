import 'package:flutter_test/flutter_test.dart';
import 'package:mspay/core/utils/phone_utils.dart';

void main() {
  group('PhoneUtils', () {
    test('normalizes Nigerian local and spaced formats to E.164', () {
      expect(PhoneUtils.normalize('08012345678'), '+2348012345678');
      expect(PhoneUtils.normalize('0801 234 5678'), '+2348012345678');
      expect(PhoneUtils.normalize('0801-234-5678'), '+2348012345678');
      expect(PhoneUtils.normalize('8012345678'), '+2348012345678');
      expect(PhoneUtils.normalize('2348012345678'), '+2348012345678');
      expect(PhoneUtils.normalize('+2348012345678'), '+2348012345678');
      expect(PhoneUtils.normalize('+23408012345678'), '+2348012345678');
      expect(PhoneUtils.normalize('002348012345678'), '+2348012345678');
    });

    test('preserves valid international E.164 numbers', () {
      expect(PhoneUtils.normalize('+447911123456'), '+447911123456');
      expect(PhoneUtils.isValid('+447911123456'), true);
    });

    test('validates phone numbers properly', () {
      expect(PhoneUtils.isValid('08012345678'), true);
      expect(PhoneUtils.isValid('+2348012345678'), true);
      expect(PhoneUtils.isValid('12345'), false);
      expect(PhoneUtils.isValid('+234801234'), false);
      expect(PhoneUtils.validate(''), isNotNull);
      expect(PhoneUtils.validate('abc'), isNotNull);
      expect(PhoneUtils.validate('08012345678'), isNull);
    });

    test('formats Nigerian numbers for display', () {
      expect(PhoneUtils.formatForDisplay('08012345678'), '+234 801 234 5678');
      expect(PhoneUtils.formatForDisplay('2348012345678'), '+234 801 234 5678');
    });
  });
}
