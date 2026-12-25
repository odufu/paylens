/// Parses human-readable quantity/value (e.g. `1 GB`, `500 MB`, `₦200`,
/// `1,000 Units`, `1 Month`, `1 e-PIN`) from package titles/codes and generates
/// normalized sort keys and search aliases so both users and admins can search
/// naturally (e.g. `"1 gig"`, `"1gb"`, `"1000mb"`, `"₦200"`, `"1000 units"`).
class PackageValueInfo {
  final String label;
  final double sortValue;
  final String searchTokens;

  const PackageValueInfo({
    required this.label,
    required this.sortValue,
    required this.searchTokens,
  });
}

class PackageValueUtils {
  static final RegExp _dataRegex = RegExp(
    r'(\d+(?:\.\d+)?)\s*(tb|gb|gigs?|mb|kb)\b',
    caseSensitive: false,
  );
  static final RegExp _unitRegex = RegExp(
    r'(\d[\d,]*(?:\.\d+)?)\s*(units?|kwh)\b',
    caseSensitive: false,
  );
  static final RegExp _durationRegex = RegExp(
    r'(\d+)\s*(days?|weeks?|months?|years?|yrs?|mins?|minutes?|hrs?|hours?)\b',
    caseSensitive: false,
  );
  static final RegExp _nairaRegex = RegExp(
    r'(?:₦|ngn|\bn)\s*(\d[\d,]*(?:\.\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _pinRegex = RegExp(
    r'(\d+)\s*(e-?pins?|pins?|tokens?|vouchers?)\b',
    caseSensitive: false,
  );

  static String _cleanNumber(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '');
  }

  static String _formatWithCommas(double value) {
    final neg = value < 0;
    final absVal = value.abs();
    final isWhole = absVal == absVal.roundToDouble();
    final parts = (isWhole ? absVal.toInt().toString() : absVal.toStringAsFixed(2)).split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    final res = parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
    return neg ? '-$res' : res;
  }

  static PackageValueInfo extract({
    required String serviceType,
    required String packageName,
    String packageCode = '',
    double baseAmount = 0.0,
  }) {
    final svc = serviceType.trim().toLowerCase();
    final name = packageName.trim();
    final combined = '$name $packageCode';
    final tokens = <String>{};

    // 1. Data / Smile / data-bearing bundles (handles combos like "1.9GB + 2GB")
    if (svc == 'data' || svc == 'smile' || _dataRegex.hasMatch(name)) {
      final matches = _dataRegex.allMatches(name).toList();
      if (matches.isNotEmpty) {
        final labels = <String>[];
        double totalMb = 0.0;

        for (final m in matches) {
          final numVal = double.tryParse(m.group(1)!) ?? 0.0;
          final rawUnit = m.group(2)!.toLowerCase();
          final numStr = _cleanNumber(numVal);

          if (rawUnit.startsWith('tb')) {
            labels.add('$numStr TB');
            totalMb += numVal * 1024 * 1024;
            tokens.addAll(['${numStr}tb', '$numStr tb', '${numStr}terabyte', '${_cleanNumber(numVal * 1000)}gb']);
          } else if (rawUnit.startsWith('g')) {
            labels.add('$numStr GB');
            totalMb += numVal * 1024;
            tokens.addAll([
              '${numStr}gb',
              '$numStr gb',
              '${numStr}gig',
              '$numStr gig',
              '${numStr}gigs',
              '$numStr gigs',
              '${_cleanNumber(numVal * 1000)}mb',
              '${_cleanNumber(numVal * 1024)}mb',
            ]);
          } else if (rawUnit.startsWith('mb')) {
            labels.add('$numStr MB');
            totalMb += numVal;
            tokens.addAll(['${numStr}mb', '$numStr mb', '${numStr}meg']);
            if (numVal >= 1000 && numVal % 1000 == 0) {
              final gb = _cleanNumber(numVal / 1000);
              tokens.addAll(['${gb}gb', '$gb gb', '$gb gig', '${gb}gig']);
            }
          } else {
            labels.add('$numStr KB');
            totalMb += numVal / 1024;
            tokens.addAll(['${numStr}kb', '$numStr kb']);
          }
        }

        // Also capture duration/minutes hint in search tokens
        for (final d in _durationRegex.allMatches(name)) {
          tokens.add('${d.group(1)}${d.group(2)!.toLowerCase()}');
          tokens.add('${d.group(1)} ${d.group(2)!.toLowerCase()}');
        }

        final display = labels.length <= 2 ? labels.join(' + ') : labels.take(2).join(' + ');
        return PackageValueInfo(
          label: display,
          sortValue: totalMb,
          searchTokens: tokens.join(' '),
        );
      }
    }

    // 2. Electricity / explicit unit-based packages (e.g. "1000 Units" / "50 kWh")
    final unitMatch = _unitRegex.firstMatch(combined);
    if (unitMatch != null) {
      final rawNum = unitMatch.group(1)!.replaceAll(',', '');
      final numVal = double.tryParse(rawNum) ?? 0.0;
      final unitWord = unitMatch.group(2)!.toLowerCase().startsWith('k') ? 'kWh' : 'Units';
      final pretty = _formatWithCommas(numVal);
      tokens.addAll([
        '$rawNum ${unitWord.toLowerCase()}',
        '$rawNum${unitWord.toLowerCase()}',
        '$pretty ${unitWord.toLowerCase()}',
        '$rawNum units',
        '$rawNum unit',
      ]);
      return PackageValueInfo(
        label: '$pretty $unitWord',
        sortValue: numVal,
        searchTokens: tokens.join(' '),
      );
    }

    // 3. Exam e-PINs (WAEC / JAMB)
    if (svc == 'waec' || svc == 'jamb') {
      final pinMatch = _pinRegex.firstMatch(name);
      final qty = pinMatch != null ? (int.tryParse(pinMatch.group(1)!) ?? 1) : 1;
      tokens.addAll([
        '$qty pin',
        '${qty}pin',
        '$qty e-pin',
        '$qty epin',
        if (baseAmount > 0) ...[_cleanNumber(baseAmount), '₦${_cleanNumber(baseAmount)}'],
      ]);
      return PackageValueInfo(
        label: qty == 1 ? '1 e-PIN' : '$qty e-PINs',
        sortValue: qty.toDouble(),
        searchTokens: tokens.join(' '),
      );
    }

    // 4. Cable TV (extract duration or default "1 Bouquet")
    if (svc == 'cable tv') {
      final durMatch = _durationRegex.firstMatch(name);
      if (durMatch != null) {
        final count = int.tryParse(durMatch.group(1)!) ?? 1;
        final rawUnit = durMatch.group(2)!.toLowerCase();
        String normUnit = rawUnit;
        double days = count.toDouble();
        if (rawUnit.startsWith('day')) {
          normUnit = count == 1 ? 'Day' : 'Days';
        } else if (rawUnit.startsWith('week')) {
          normUnit = count == 1 ? 'Week' : 'Weeks';
          days = count * 7.0;
        } else if (rawUnit.startsWith('month')) {
          normUnit = count == 1 ? 'Month' : 'Months';
          days = count * 30.0;
        } else if (rawUnit.startsWith('year') || rawUnit.startsWith('yr')) {
          normUnit = count == 1 ? 'Year' : 'Years';
          days = count * 365.0;
        }
        tokens.addAll(['$count ${normUnit.toLowerCase()}', '$count${normUnit.toLowerCase()}']);
        if (baseAmount > 0) {
          tokens.addAll([_cleanNumber(baseAmount), '₦${_cleanNumber(baseAmount)}']);
        }
        return PackageValueInfo(
          label: '$count $normUnit',
          sortValue: days,
          searchTokens: tokens.join(' '),
        );
      }
      if (baseAmount > 0) {
        tokens.addAll([_cleanNumber(baseAmount), '₦${_cleanNumber(baseAmount)}', '1 bouquet', '1 month']);
      }
      return PackageValueInfo(
        label: '1 Bouquet',
        sortValue: baseAmount,
        searchTokens: tokens.join(' '),
      );
    }

    // 5. Variable Electricity / Airtime / Betting
    if (svc == 'electricity') {
      return const PackageValueInfo(
        label: 'Variable Units',
        sortValue: 0,
        searchTokens: 'units unit kwh electricity prepaid postpaid',
      );
    }

    final nairaMatch = _nairaRegex.firstMatch(name);
    final nairaVal = nairaMatch != null
        ? (double.tryParse(nairaMatch.group(1)!.replaceAll(',', '')) ?? baseAmount)
        : baseAmount;
    if (nairaVal > 0) {
      final clean = _cleanNumber(nairaVal);
      final pretty = _formatWithCommas(nairaVal);
      tokens.addAll([clean, '₦$clean', 'n$clean', '$clean naira', pretty, '₦$pretty']);
      return PackageValueInfo(
        label: '₦$pretty',
        sortValue: nairaVal,
        searchTokens: tokens.join(' '),
      );
    }

    return const PackageValueInfo(
      label: '—',
      sortValue: 0,
      searchTokens: '',
    );
  }

  /// Extracts a normalized duration in days (e.g. 12 hours -> 0.5, 1 week -> 7,
  /// 1 month -> 30, 30 days -> 30). Skips talk-time voice bonuses like "1.5mins".
  static double? extractDurationDays(String packageName) {
    final lower = packageName.toLowerCase();
    for (final m in _durationRegex.allMatches(lower)) {
      final numVal = double.tryParse(m.group(1)!) ?? 0.0;
      if (numVal <= 0) continue;
      final unit = m.group(2)!.toLowerCase();
      // Voice call bonuses (e.g. "+ 1.5mins.") are not plan validity durations.
      if (unit.startsWith('min')) continue;
      if (unit.startsWith('h')) return numVal / 24.0;
      if (unit.startsWith('d')) return numVal;
      if (unit.startsWith('w')) return numVal * 7.0;
      if (unit.startsWith('m')) return numVal * 30.0;
      if (unit.startsWith('y')) return numVal * 365.0;
    }
    if (lower.contains('yearly') || lower.contains('annual')) return 365.0;
    if (lower.contains('quarterly')) return 90.0;
    if (lower.contains('bi-weekly') || lower.contains('biweekly')) return 14.0;
    if (lower.contains('monthly')) return 30.0;
    if (lower.contains('weekly')) return 7.0;
    if (lower.contains('daily') || lower.contains('today')) return 1.0;
    if (lower.contains('night')) return 0.5;
    return null;
  }

  /// Formats a normalized duration in days into a compact badge label.
  static String formatDuration(double days) {
    if (days <= 0) return '';
    if (days < 1.0) {
      final hrs = (days * 24).round();
      if (hrs <= 0) return '';
      return hrs == 1 ? '1 hr' : '$hrs hrs';
    }
    if (days >= 360 && days % 365 < 5) {
      final yrs = (days / 365).round();
      return yrs == 1 ? '1 yr' : '$yrs yrs';
    }
    if (days == days.roundToDouble()) {
      final d = days.toInt();
      return d == 1 ? '1 day' : '$d days';
    }
    return '${_cleanNumber(days)} days';
  }
}
