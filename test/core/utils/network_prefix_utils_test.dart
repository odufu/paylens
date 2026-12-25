import 'package:flutter_test/flutter_test.dart';
import 'package:mspay/core/utils/network_prefix_utils.dart';

void main() {
  group('NetworkPrefixUtils', () {
    test('normalizes Nigerian numbers to 11-digit local format', () {
      expect(NetworkPrefixUtils.toLocalNumber('+2348031234567'), '08031234567');
      expect(NetworkPrefixUtils.toLocalNumber('234 802 123 4567'), '08021234567');
      expect(NetworkPrefixUtils.toLocalNumber('8051234567'), '08051234567');
      expect(NetworkPrefixUtils.toLocalNumber('08091234567'), '08091234567');
    });

    test('detects Nigerian mobile networks from prefix', () {
      expect(NetworkPrefixUtils.detectNetworkCode('08031234567'), 'mtn');
      expect(NetworkPrefixUtils.detectNetworkCode('08021234567'), 'airtel');
      expect(NetworkPrefixUtils.detectNetworkCode('08051234567'), 'glo');
      expect(NetworkPrefixUtils.detectNetworkCode('08091234567'), '9mobile');
      expect(NetworkPrefixUtils.detectNetworkCode('+2349161234567'), 'mtn');
    });

    test('enforces strict network matching for bulk receiver lists', () {
      expect(NetworkPrefixUtils.validatePhoneForProvider('08031234567', 'mtn'), isNull);
      expect(
        NetworkPrefixUtils.validatePhoneForProvider('08021234567', 'mtn'),
        contains('Airtel'),
      );
      expect(
        NetworkPrefixUtils.validatePhoneForProvider('080312', 'mtn'),
        contains('11-digit'),
      );
    });

    test('validates Nigerian electricity meter numbers', () {
      expect(NetworkPrefixUtils.validateMeterNumber('45012345678'), isNull);
      expect(NetworkPrefixUtils.validateMeterNumber('1111111111111'), isNull);
      expect(NetworkPrefixUtils.validateMeterNumber('12345'), isNotNull);
    });
  });
}
