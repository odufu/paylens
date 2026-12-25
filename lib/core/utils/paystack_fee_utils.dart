/// Estimates Paystack Nigeria deposit fees and net wallet credit.
/// Matches the server-side fallback in `public.credit_user_wallet`:
/// 1.5% for deposits below ₦2,500; 1.5% + ₦100 for ₦2,500+, capped at ₦2,000.
/// Actual fee charged by Paystack (returned in `/transaction/verify`) always wins on settlement.
class PaystackFeeUtils {
  static const double minDepositNaira = 100.0;
  static const double rate = 0.015;
  static const double flatThresholdNaira = 2500.0;
  static const double flatFeeNaira = 100.0;
  static const double capNaira = 2000.0;

  static double _round2(double value) => (value * 100).round() / 100.0;

  static double estimateFee(double grossAmount) {
    if (!grossAmount.isFinite || grossAmount <= 0) return 0.0;
    final pctFee = _round2(grossAmount * rate);
    final raw = pctFee + (grossAmount >= flatThresholdNaira ? flatFeeNaira : 0.0);
    final capped = raw > capNaira ? capNaira : raw;
    final maxAllowed = grossAmount > 0.01 ? _round2(grossAmount - 0.01) : 0.0;
    return _round2(capped > maxAllowed ? maxAllowed : capped);
  }

  static double estimateNetCredit(double grossAmount) {
    if (!grossAmount.isFinite || grossAmount <= 0) return 0.0;
    final fee = estimateFee(grossAmount);
    return _round2(grossAmount - fee);
  }
}
