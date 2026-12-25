import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/package_value_utils.dart';

class CuratedHotDeal {
  final Map<String, dynamic> raw;
  final String code;
  final String name;
  final String valueLabel;
  final double dataMb;
  final double price;
  final double? durationDays;
  final String durationLabel;
  final double? pricePerGb;
  final String planType;
  final String badgeKey;

  const CuratedHotDeal({
    required this.raw,
    required this.code,
    required this.name,
    required this.valueLabel,
    required this.dataMb,
    required this.price,
    required this.durationDays,
    required this.durationLabel,
    required this.pricePerGb,
    required this.planType,
    required this.badgeKey,
  });
}

/// Shared Hot Deals curator prioritizing **least ₦/GB first** with **Weekly plans preferred**.
class HotDealCurator {
  static String _shortPlanType(String dataType, String name) {
    final dt = dataType.toLowerCase();
    final n = name.toLowerCase();
    if (dt.contains('sme') || n.contains('sme')) return 'SME';
    if (dt.contains('awoof') || n.contains('awoof')) return 'Awoof';
    if (dt.contains('direct') || n.contains('direct')) return 'Direct';
    if (dt.contains('gifting') || n.contains('gifting')) return 'Gifting';
    return '';
  }

  static List<CuratedHotDeal> curate(
    List<Map<String, dynamic>> packages, {
    String serviceHint = 'Data',
    int maxCount = 3,
  }) {
    if (packages.isEmpty) return const [];

    final pool = <CuratedHotDeal>[];
    for (final p in packages) {
      final code = (p['code'] ?? p['variation_code'] ?? '').toString();
      final name = (p['name'] ?? '').toString();
      final dataType = (p['data_type'] ?? '').toString();
      final finalPrice = ((p['amount'] ?? p['variation_amount'] ?? 0) as num).toDouble();
      final basePrice = ((p['base_amount'] ?? finalPrice) as num).toDouble();
      if (finalPrice <= 0) continue;

      final valueInfo = PackageValueUtils.extract(
        serviceType: serviceHint,
        packageName: name,
        packageCode: code,
        baseAmount: basePrice,
      );
      final dataMb = valueInfo.sortValue;
      if (dataMb <= 0) continue;

      final durDays = PackageValueUtils.extractDurationDays(name);
      final durLabel = durDays != null ? PackageValueUtils.formatDuration(durDays) : '';
      final pricePerGb = dataMb >= 10 ? finalPrice / (dataMb / 1024.0) : null;

      pool.add(CuratedHotDeal(
        raw: p,
        code: code,
        name: name,
        valueLabel: valueInfo.label,
        dataMb: dataMb,
        price: finalPrice,
        durationDays: durDays,
        durationLabel: durLabel,
        pricePerGb: pricePerGb,
        planType: _shortPlanType(dataType, name),
        badgeKey: 'hot_best_value',
      ));
    }

    final candidates = pool.where((d) => d.pricePerGb != null).toList();
    if (candidates.isEmpty) return const [];

    final picks = <CuratedHotDeal>[];
    final used = <String>{};

    void addPick(CuratedHotDeal? d, String badgeKey) {
      if (d == null || used.contains(d.code)) return;
      used.add(d.code);
      picks.add(CuratedHotDeal(
        raw: d.raw,
        code: d.code,
        name: d.name,
        valueLabel: d.valueLabel,
        dataMb: d.dataMb,
        price: d.price,
        durationDays: d.durationDays,
        durationLabel: d.durationLabel,
        pricePerGb: d.pricePerGb,
        planType: d.planType,
        badgeKey: badgeKey,
      ));
    }

    int byValueAsc(CuratedHotDeal a, CuratedHotDeal b) {
      final av = a.pricePerGb ?? double.infinity;
      final bv = b.pricePerGb ?? double.infinity;
      final c = av.compareTo(bv);
      return c != 0 ? c : a.price.compareTo(b.price);
    }

    bool isWeekly(CuratedHotDeal p) =>
        p.durationDays != null && p.durationDays! > 2.1 && p.durationDays! <= 10.5;
    bool isDaily(CuratedHotDeal p) => p.durationDays != null && p.durationDays! <= 2.1;
    bool isMonthly(CuratedHotDeal p) =>
        p.durationDays != null && p.durationDays! >= 20 && p.durationDays! <= 35;

    final weeklyBig = candidates.where((p) => isWeekly(p) && p.dataMb >= 1000).toList()..sort(byValueAsc);
    final weeklyTarget = maxCount <= 3 ? 2 : (maxCount <= 4 ? 2 : 4);
    for (int i = 0; i < weeklyBig.length && i < weeklyTarget && picks.length < maxCount; i++) {
      addPick(weeklyBig[i], i == 0 ? 'hot_best_weekly' : 'hot_cheap_weekly');
    }

    final monthlyPractical = candidates
        .where((p) => isMonthly(p) && p.dataMb >= 1000 && p.price <= 20000 && !used.contains(p.code))
        .toList()
      ..sort(byValueAsc);
    final monthlyAny = candidates.where((p) => isMonthly(p) && !used.contains(p.code)).toList()
      ..sort(byValueAsc);
    final monthlyPool = monthlyPractical.isNotEmpty ? monthlyPractical : monthlyAny;
    if (monthlyPool.isNotEmpty && picks.length < maxCount) {
      addPick(monthlyPool.first, 'hot_best_monthly');
    }

    final dailyBest = candidates.where((p) => isDaily(p) && p.dataMb >= 500 && !used.contains(p.code)).toList()
      ..sort(byValueAsc);
    if (dailyBest.isNotEmpty && picks.length < maxCount) {
      addPick(dailyBest.first, 'hot_best_daily');
    }

    final rest = candidates.where((p) => !used.contains(p.code)).toList()..sort(byValueAsc);
    for (final p in rest) {
      if (picks.length >= maxCount) break;
      addPick(p, isWeekly(p) ? 'hot_cheap_weekly' : 'hot_best_value');
    }

    picks.sort((a, b) {
      final aWk = isWeekly(a) ? 0 : 1;
      final bWk = isWeekly(b) ? 0 : 1;
      if (aWk != bWk) return aWk - bWk;
      return byValueAsc(a, b);
    });

    return picks.take(maxCount).toList();
  }
}

/// Minimal inline **Hot Deals** row (single row of 3 compact cards) + clean CTA
/// opening the full searchable [PackagePickerSheet] on the Hot tab.
class HotDealsInlineSection extends StatelessWidget {
  final List<Map<String, dynamic>> packages;
  final Map<String, dynamic>? selectedPackage;
  final bool isLoading;
  final bool isLiveCatalog;
  final String serviceHint;
  final ValueChanged<Map<String, dynamic>> onSelectPackage;
  final VoidCallback onBrowseAll;

  const HotDealsInlineSection({
    super.key,
    required this.packages,
    required this.selectedPackage,
    required this.onSelectPackage,
    required this.onBrowseAll,
    this.isLoading = false,
    this.isLiveCatalog = false,
    this.serviceHint = 'Data',
  });

  String _compactPrice(double amount) {
    if (amount == amount.roundToDouble()) {
      final s = CurrencyFormatter.format(amount);
      return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
    }
    return CurrencyFormatter.format(amount);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final brandAccent = isDark ? AppColors.accentLime : AppColors.primaryForest;
    final brandGreenText = isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest;
    final primaryText = isDark ? Colors.white : AppColors.textDark;
    final secondaryText = isDark ? const Color(0xFF9FB0A8) : AppColors.textGrey;

    final hotDeals = HotDealCurator.curate(packages, serviceHint: serviceHint, maxCount: 3);
    final selectedCode = (selectedPackage?['code'] ?? selectedPackage?['variation_code'])?.toString();
    final selectedInHot = selectedCode != null && hotDeals.any((d) => d.code == selectedCode);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact header
        Row(
          children: [
            Icon(LucideIcons.flame, size: 15, color: brandAccent),
            const SizedBox(width: 5),
            Text(
              context.tr('hot_deals_title'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: primaryText),
            ),
            const Spacer(),
            if (isLoading)
              SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(strokeWidth: 2, color: brandAccent),
              )
            else if (packages.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isLiveCatalog) ...[
                    Container(
                      width: 5.5,
                      height: 5.5,
                      decoration: const BoxDecoration(color: AppColors.successGreen, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    context.tr('live_plans_count', {'n': '${packages.length}'}),
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: brandGreenText),
                  ),
                ],
              ),
          ],
        ),

        // Selected plan pill when user picked a plan outside the 3 compact hot cards
        if (selectedPackage != null && !selectedInHot) ...[
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: onBrowseAll,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8.5),
              decoration: BoxDecoration(
                color: AppColors.primaryForest.withValues(alpha: isDark ? 0.28 : 0.07),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: isDark ? AppColors.accentLime.withValues(alpha: 0.65) : AppColors.primaryForest,
                  width: 1.3,
                ),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.checkCircle2, size: 15, color: brandAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      selectedPackage!['name']?.toString() ?? '',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primaryText),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _compactPrice(((selectedPackage!['amount'] ?? selectedPackage!['variation_amount'] ?? 0) as num).toDouble()),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: brandGreenText),
                  ),
                ],
              ),
            ),
          ),
        ],

        // Minimal single row of 3 small hot deal cards
        if (hotDeals.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              for (int i = 0; i < hotDeals.length; i++) ...[
                if (i > 0) const SizedBox(width: 7),
                Expanded(
                  child: _buildCompactCard(
                    context: context,
                    deal: hotDeals[i],
                    isSelected: selectedCode != null && selectedCode == hotDeals[i].code,
                    isDark: isDark,
                    brandAccent: brandAccent,
                    brandGreenText: brandGreenText,
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                  ),
                ),
              ],
            ],
          ),
        ],

        // Clean compact CTA button to open full picker (defaults to Hot tab)
        const SizedBox(height: 9),
        OutlinedButton(
          onPressed: onBrowseAll,
          style: OutlinedButton.styleFrom(
            backgroundColor: isDark
                ? AppColors.primaryForest.withValues(alpha: 0.22)
                : AppColors.primaryForest.withValues(alpha: 0.05),
            foregroundColor: brandAccent,
            side: BorderSide(
              color: isDark ? AppColors.accentLime.withValues(alpha: 0.5) : AppColors.primaryForest,
              width: 1.2,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            minimumSize: const Size(double.infinity, 40),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(LucideIcons.search, size: 15),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  packages.isNotEmpty
                      ? context.tr('browse_search_all_plans', {'n': '${packages.length}'})
                      : context.tr('load_packages'),
                  style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 5),
              const Icon(LucideIcons.chevronRight, size: 15),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompactCard({
    required BuildContext context,
    required CuratedHotDeal deal,
    required bool isSelected,
    required bool isDark,
    required Color brandAccent,
    required Color brandGreenText,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final shortDur = deal.durationLabel
        .replaceAll(' days', 'd')
        .replaceAll(' day', 'd')
        .replaceAll(' hrs', 'h');

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => onSelectPackage(deal.raw),
      child: Container(
        height: 92,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primaryForest.withValues(alpha: isDark ? 0.42 : 0.12)
              : (isDark ? const Color(0xFF151F1B) : const Color(0xFFF6FBF8)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? brandAccent
                : (isDark ? const Color(0xFF283C33) : const Color(0xFFCDE0D6)),
            width: isSelected ? 1.7 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (shortDur.isNotEmpty)
                  Text(
                    shortDur,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: isDark ? const Color(0xFFA7F3D0) : const Color(0xFF065F46),
                    ),
                  ),
                const Spacer(),
                if (isSelected)
                  Icon(LucideIcons.checkCircle2, size: 13, color: brandAccent)
                else
                  Icon(LucideIcons.flame, size: 11, color: brandAccent.withValues(alpha: 0.85)),
              ],
            ),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                deal.valueLabel != '—' ? deal.valueLabel : deal.name,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                  color: primaryText,
                  height: 1.05,
                ),
              ),
            ),
            if (deal.planType.isNotEmpty)
              Text(
                deal.planType,
                style: TextStyle(fontSize: 9.2, fontWeight: FontWeight.w600, color: secondaryText),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _compactPrice(deal.price),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  color: brandGreenText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
