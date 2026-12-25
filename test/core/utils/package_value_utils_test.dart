import 'package:flutter_test/flutter_test.dart';
import 'package:mspay/core/utils/package_value_utils.dart';

void main() {
  group('PackageValueUtils duration helpers', () {
    test('extracts days, weeks, months, years, and keywords', () {
      expect(PackageValueUtils.extractDurationDays('500MB Daily Plan - 1 day'), 1.0);
      expect(PackageValueUtils.extractDurationDays('1GB - 7 days (SME)'), 7.0);
      expect(PackageValueUtils.extractDurationDays('2GB Weekly Plan'), 7.0);
      expect(PackageValueUtils.extractDurationDays('10GB - 30 days (Direct)'), 30.0);
      expect(PackageValueUtils.extractDurationDays('50GB Monthly Bundle'), 30.0);
      expect(PackageValueUtils.extractDurationDays('2.5GB 2 weeks'), 14.0);
      expect(PackageValueUtils.extractDurationDays('100GB Yearly Plan'), 365.0);
      expect(PackageValueUtils.extractDurationDays('500MB Night Plan'), 0.5);
      expect(PackageValueUtils.extractDurationDays('1.5GB 6 hrs'), 0.25);
      expect(PackageValueUtils.extractDurationDays('DSTV Compact'), isNull);
    });

    test('formats durations cleanly', () {
      expect(PackageValueUtils.formatDuration(0.25), '6 hrs');
      expect(PackageValueUtils.formatDuration(1.0), '1 day');
      expect(PackageValueUtils.formatDuration(7.0), '7 days');
      expect(PackageValueUtils.formatDuration(30.0), '30 days');
      expect(PackageValueUtils.formatDuration(365.0), '1 yr');
    });
  });
}
