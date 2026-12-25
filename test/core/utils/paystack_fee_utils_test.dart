import 'package:flutter_test/flutter_test.dart';
import 'package:mspay/core/utils/paystack_fee_utils.dart';

void main() {
  group('PaystackFeeUtils', () {
    test('charges 1.5% below ₦2,500', () {
      expect(PaystackFeeUtils.estimateFee(1000), 15.00);
      expect(PaystackFeeUtils.estimateNetCredit(1000), 985.00);
      expect(PaystackFeeUtils.estimateFee(2000), 30.00);
      expect(PaystackFeeUtils.estimateNetCredit(2000), 1970.00);
      expect(PaystackFeeUtils.estimateFee(2499), 37.49);
    });

    test('charges 1.5% + ₦100 from ₦2,500 upward', () {
      expect(PaystackFeeUtils.estimateFee(2500), 137.50);
      expect(PaystackFeeUtils.estimateNetCredit(2500), 2362.50);
      expect(PaystackFeeUtils.estimateFee(10000), 250.00);
      expect(PaystackFeeUtils.estimateNetCredit(10000), 9750.00);
    });

    test('caps Paystack fee at ₦2,000', () {
      expect(PaystackFeeUtils.estimateFee(200000), 2000.00);
      expect(PaystackFeeUtils.estimateNetCredit(200000), 198000.00);
    });

    test('handles zero and negative amounts safely', () {
      expect(PaystackFeeUtils.estimateFee(0), 0.0);
      expect(PaystackFeeUtils.estimateNetCredit(-50), 0.0);
    });
  });
}
