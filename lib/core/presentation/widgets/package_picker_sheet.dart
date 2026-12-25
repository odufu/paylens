import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/package_value_utils.dart';

enum _PackageSort {
  defaultOrder,
  priceLow,
  priceHigh,
  dataHigh,
  dataLow,
  durationShort,
  durationLong,
  bestValue,
}

enum _DataSizeRange {
  any,
  under500Mb,
  from500MbTo2Gb,
  from2GbTo5Gb,
  from5GbTo20Gb,
  over20Gb,
}

enum _DurationFilter {
  any,
  upTo1Day,
  from2To7Days,
  upTo14Days,
  monthly30Days,
  over30Days,
}

/// Modern searchable bottom-sheet package selector with:
/// - Instant multi-term search (name, code, qty like "1 gig", "500mb", "SME")
/// - Plan type & quick duration chips
/// - Expandable filter drawer: Data Quantity range, Price Range slider + presets, Duration buckets
/// - Sorting: Default, Price ↑/↓, Data Qty ↑/↓, Duration ↑/↓, Best Value (₦/GB)
/// - Cashback badges, strikethrough base price, and unit-value hints
class PackagePickerSheet extends StatefulWidget {
  final String title;
  final List<Map<String, dynamic>> packages;
  final String? selectedCode;
  final String? initialFilter;

  const PackagePickerSheet({
    super.key,
    required this.title,
    required this.packages,
    this.selectedCode,
    this.initialFilter,
  });

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required String title,
    required List<Map<String, dynamic>> packages,
    String? selectedCode,
    String? initialFilter,
  }) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PackagePickerSheet(
        title: title,
        packages: packages,
        selectedCode: selectedCode,
        initialFilter: initialFilter,
      ),
    );
  }

  @override
  State<PackagePickerSheet> createState() => _PackagePickerSheetState();
}

class _IndexedPackage {
  final Map<String, dynamic> raw;
  final int originalIndex;
  final String code;
  final String name;
  final String dataType;
  final String valueLabel;
  final double dataMb;
  final double price;
  final double? durationDays;
  final String durationLabel;
  final double? pricePerGb;
  final String searchBlob;

  const _IndexedPackage({
    required this.raw,
    required this.originalIndex,
    required this.code,
    required this.name,
    required this.dataType,
    required this.valueLabel,
    required this.dataMb,
    required this.price,
    required this.durationDays,
    required this.durationLabel,
    required this.pricePerGb,
    required this.searchBlob,
  });
}

class _PackagePickerSheetState extends State<PackagePickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';
  String _activeFilter = 'All';
  bool _hasUserChangedFilter = false;
  _PackageSort _sort = _PackageSort.defaultOrder;
  _DataSizeRange _dataRange = _DataSizeRange.any;
  _DurationFilter _durationFilter = _DurationFilter.any;
  bool _showFiltersPanel = false;

  double _minCatalogPrice = 0;
  double _maxCatalogPrice = 0;
  RangeValues? _priceRange;

  bool _hasDataSizes = false;
  bool _hasDurations = false;
  late List<_IndexedPackage> _indexed;
  late List<String> _filterTags;

  @override
  void initState() {
    super.initState();
    _buildIndex();
  }

  @override
  void didUpdateWidget(covariant PackagePickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.packages, widget.packages)) {
      _buildIndex();
    }
  }

  void _buildIndex() {
    final tags = <String>{'All'};
    final svcGuess = widget.title;
    final svcLow = svcGuess.toLowerCase();
    final isDataLike = svcLow.contains('data') || svcLow.contains('smile');

    double minP = double.infinity;
    double maxP = 0.0;
    bool anyData = false;
    bool anyDur = false;

    _indexed = [];
    for (int i = 0; i < widget.packages.length; i++) {
      final p = widget.packages[i];
      final code = (p['code'] ?? p['variation_code'] ?? '').toString();
      final name = (p['name'] ?? '').toString();
      final dataType = (p['data_type'] ?? '').toString();
      final finalPrice = ((p['amount'] ?? p['variation_amount'] ?? 0) as num).toDouble();
      final basePrice = ((p['base_amount'] ?? finalPrice) as num).toDouble();

      final valueInfo = PackageValueUtils.extract(
        serviceType: svcGuess,
        packageName: name,
        packageCode: code,
        baseAmount: basePrice,
      );

      final isMbValue = isDataLike || RegExp(r'\b(kb|mb|gb|tb)\b', caseSensitive: false).hasMatch(valueInfo.label);
      final dataMb = isMbValue ? valueInfo.sortValue : 0.0;
      if (dataMb > 0) anyData = true;

      final durDays = PackageValueUtils.extractDurationDays(name);
      final durLabel = durDays != null ? PackageValueUtils.formatDuration(durDays) : '';
      if (durDays != null && durDays > 0) anyDur = true;

      final pricePerGb = (dataMb >= 10 && finalPrice > 0)
          ? finalPrice / (dataMb / 1024.0)
          : null;

      if (finalPrice > 0) {
        if (finalPrice < minP) minP = finalPrice;
        if (finalPrice > maxP) maxP = finalPrice;
      }

      final nameLow = name.toLowerCase();
      final dtLow = dataType.toLowerCase();
      if (dtLow.contains('sme') || nameLow.contains('sme')) tags.add('SME');
      if (dtLow.contains('direct') || nameLow.contains('direct')) tags.add('Direct');
      if (nameLow.contains('awoof')) tags.add('Awoof');
      if (durDays != null && durDays <= 1) tags.add('Daily');
      if (durDays != null && durDays >= 6 && durDays <= 8) tags.add('Weekly');
      if (durDays != null && durDays >= 28 && durDays <= 31) tags.add('Monthly');

      _indexed.add(
        _IndexedPackage(
          raw: p,
          originalIndex: i,
          code: code,
          name: name,
          dataType: dtLow,
          valueLabel: valueInfo.label,
          dataMb: dataMb,
          price: finalPrice,
          durationDays: durDays,
          durationLabel: durLabel,
          pricePerGb: pricePerGb,
          searchBlob:
              '$nameLow ${code.toLowerCase()} $dtLow ${valueInfo.label.toLowerCase()} ${valueInfo.searchTokens} ${durLabel.toLowerCase()}'
                  .trim(),
        ),
      );
    }

    if (anyData) {
      _filterTags = ['Hot', ...tags];
    } else {
      _filterTags = tags.toList();
    }
    if (!_hasUserChangedFilter || !_filterTags.contains(_activeFilter)) {
      final preferred = widget.initialFilter;
      if (preferred != null && _filterTags.contains(preferred)) {
        _activeFilter = preferred;
      } else {
        _activeFilter = anyData ? 'Hot' : 'All';
      }
    }
    _hasDataSizes = anyData;
    _hasDurations = anyDur;
    _minCatalogPrice = minP.isFinite ? minP.floorToDouble() : 0.0;
    _maxCatalogPrice = maxP > _minCatalogPrice ? maxP.ceilToDouble() : _minCatalogPrice;
    _priceRange = _maxCatalogPrice > _minCatalogPrice
        ? RangeValues(_minCatalogPrice, _maxCatalogPrice)
        : null;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _isPriceRangeActive {
    if (_priceRange == null || _maxCatalogPrice <= _minCatalogPrice) return false;
    return _priceRange!.start > _minCatalogPrice + 0.5 ||
        _priceRange!.end < _maxCatalogPrice - 0.5;
  }

  int get _activeAdvancedFilterCount {
    int count = 0;
    if (_dataRange != _DataSizeRange.any) count++;
    if (_durationFilter != _DurationFilter.any) count++;
    if (_isPriceRangeActive) count++;
    return count;
  }

  void _resetAllFilters() {
    setState(() {
      _searchController.clear();
      _query = '';
      _hasUserChangedFilter = false;
      _activeFilter = _hasDataSizes ? 'Hot' : 'All';
      _sort = _PackageSort.defaultOrder;
      _dataRange = _DataSizeRange.any;
      _durationFilter = _DurationFilter.any;
      if (_maxCatalogPrice > _minCatalogPrice) {
        _priceRange = RangeValues(_minCatalogPrice, _maxCatalogPrice);
      }
    });
  }

  bool _matchesDataRange(double mb) {
    if (_dataRange == _DataSizeRange.any) return true;
    if (mb <= 0) return false;
    switch (_dataRange) {
      case _DataSizeRange.under500Mb:
        return mb < 500;
      case _DataSizeRange.from500MbTo2Gb:
        return mb >= 500 && mb <= 2048;
      case _DataSizeRange.from2GbTo5Gb:
        return mb > 2048 && mb <= 5120;
      case _DataSizeRange.from5GbTo20Gb:
        return mb > 5120 && mb <= 20480;
      case _DataSizeRange.over20Gb:
        return mb > 20480;
      case _DataSizeRange.any:
        return true;
    }
  }

  bool _matchesDuration(double? days) {
    if (_durationFilter == _DurationFilter.any) return true;
    if (days == null || days <= 0) return false;
    switch (_durationFilter) {
      case _DurationFilter.upTo1Day:
        return days <= 1.05;
      case _DurationFilter.from2To7Days:
        return days > 1.05 && days <= 7.5;
      case _DurationFilter.upTo14Days:
        return days > 7.5 && days <= 15.0;
      case _DurationFilter.monthly30Days:
        return days > 15.0 && days <= 32.0;
      case _DurationFilter.over30Days:
        return days > 32.0;
      case _DurationFilter.any:
        return true;
    }
  }

  List<_IndexedPackage> get _filteredPackages {
    final q = _query.trim().toLowerCase();
    final terms = q.isEmpty ? const <String>[] : q.split(RegExp(r'\s+'));
    final pr = _priceRange;
    final checkPrice = _isPriceRangeActive && pr != null;

    final list = _indexed.where((item) {
      if (_activeFilter != 'All' && _activeFilter != 'Hot') {
        final f = _activeFilter.toLowerCase();
        final name = item.name.toLowerCase();
        final dt = item.dataType;
        final dd = item.durationDays;
        final matchesTag = (f == 'sme' && (dt.contains('sme') || name.contains('sme'))) ||
            (f == 'direct' && (dt.contains('direct') || name.contains('direct'))) ||
            (f == 'awoof' && name.contains('awoof')) ||
            (f == 'daily' && dd != null && dd <= 1.05) ||
            (f == 'weekly' && dd != null && dd >= 6 && dd <= 8) ||
            (f == 'monthly' && dd != null && dd >= 28 && dd <= 31);
        if (!matchesTag) return false;
      }

      if (!_matchesDataRange(item.dataMb)) return false;
      if (!_matchesDuration(item.durationDays)) return false;
      if (checkPrice && (item.price < pr.start - 0.01 || item.price > pr.end + 0.01)) {
        return false;
      }

      if (terms.isEmpty) return true;
      return terms.every((t) => item.searchBlob.contains(t));
    }).toList();

    switch (_sort) {
      case _PackageSort.priceLow:
        list.sort((a, b) => a.price.compareTo(b.price));
        break;
      case _PackageSort.priceHigh:
        list.sort((a, b) => b.price.compareTo(a.price));
        break;
      case _PackageSort.dataHigh:
        list.sort((a, b) {
          final cmp = b.dataMb.compareTo(a.dataMb);
          return cmp != 0 ? cmp : a.price.compareTo(b.price);
        });
        break;
      case _PackageSort.dataLow:
        list.sort((a, b) {
          if (a.dataMb == 0 && b.dataMb > 0) return 1;
          if (b.dataMb == 0 && a.dataMb > 0) return -1;
          final cmp = a.dataMb.compareTo(b.dataMb);
          return cmp != 0 ? cmp : a.price.compareTo(b.price);
        });
        break;
      case _PackageSort.durationShort:
        list.sort((a, b) {
          final ad = a.durationDays ?? double.infinity;
          final bd = b.durationDays ?? double.infinity;
          final cmp = ad.compareTo(bd);
          return cmp != 0 ? cmp : a.price.compareTo(b.price);
        });
        break;
      case _PackageSort.durationLong:
        list.sort((a, b) {
          final ad = a.durationDays ?? -1.0;
          final bd = b.durationDays ?? -1.0;
          final cmp = bd.compareTo(ad);
          return cmp != 0 ? cmp : a.price.compareTo(b.price);
        });
        break;
      case _PackageSort.bestValue:
        list.sort((a, b) {
          final av = a.pricePerGb ?? double.infinity;
          final bv = b.pricePerGb ?? double.infinity;
          final cmp = av.compareTo(bv);
          return cmp != 0 ? cmp : a.price.compareTo(b.price);
        });
        break;
      case _PackageSort.defaultOrder:
        break;
    }

    return list;
  }

  /// Curates the highest-value deals prioritizing **least ₦/GB first** with
  /// **Weekly plans given top preference** (so e.g. 10GB/20GB weekly value deals appear front & center).
  List<(_IndexedPackage item, String badgeKey)> _curateHotDeals(List<_IndexedPackage> pool) {
    final candidates = pool.where((p) => p.dataMb > 0 && p.price > 0 && p.pricePerGb != null).toList();
    if (candidates.isEmpty) return const [];

    final picks = <(_IndexedPackage, String)>[];
    final used = <String>{};

    void addPick(_IndexedPackage? p, String badgeKey) {
      if (p == null || used.contains(p.code)) return;
      used.add(p.code);
      picks.add((p, badgeKey));
    }

    int byValueAsc(_IndexedPackage a, _IndexedPackage b) {
      final av = a.pricePerGb ?? double.infinity;
      final bv = b.pricePerGb ?? double.infinity;
      final c = av.compareTo(bv);
      return c != 0 ? c : a.price.compareTo(b.price);
    }

    int byPriceAsc(_IndexedPackage a, _IndexedPackage b) => a.price.compareTo(b.price);

    bool isWeekly(_IndexedPackage p) =>
        p.durationDays != null && p.durationDays! > 2.1 && p.durationDays! <= 10.5;
    bool isDaily(_IndexedPackage p) =>
        p.durationDays != null && p.durationDays! <= 2.1;
    bool isMonthly(_IndexedPackage p) =>
        p.durationDays != null && p.durationDays! >= 20 && p.durationDays! <= 35;

    // 1. Priority: top 4 Weekly plans strictly by least ₦/GB (preferring >= 1GB)
    final weeklyBig = candidates.where((p) => isWeekly(p) && p.dataMb >= 1000).toList()..sort(byValueAsc);
    for (int i = 0; i < weeklyBig.length && i < 4; i++) {
      addPick(weeklyBig[i], i == 0 ? 'hot_best_weekly' : 'hot_cheap_weekly');
    }
    if (picks.length < 4) {
      final weeklyAll = candidates.where((p) => isWeekly(p) && !used.contains(p.code)).toList()..sort(byValueAsc);
      for (final p in weeklyAll) {
        if (picks.length >= 4) break;
        addPick(p, 'hot_cheap_weekly');
      }
    }

    // 2. Best Monthly plans by least ₦/GB (preferring accessible <= ₦20,000 plans first)
    final monthlyPractical = candidates
        .where((p) => isMonthly(p) && p.dataMb >= 1000 && p.price <= 20000 && !used.contains(p.code))
        .toList()
      ..sort(byValueAsc);
    final monthlyAny = candidates
        .where((p) => isMonthly(p) && !used.contains(p.code))
        .toList()
      ..sort(byValueAsc);
    final monthlyPool = monthlyPractical.isNotEmpty ? monthlyPractical : monthlyAny;
    for (int i = 0; i < monthlyPool.length && picks.length < 6; i++) {
      addPick(monthlyPool[i], i == 0 ? 'hot_best_monthly' : 'hot_cheap_monthly');
    }

    // 3. Best Daily plan by least ₦/GB
    final dailyBest = candidates
        .where((p) => isDaily(p) && p.dataMb >= 500 && !used.contains(p.code))
        .toList()
      ..sort(byValueAsc);
    if (dailyBest.isNotEmpty) {
      addPick(dailyBest.first, 'hot_best_daily');
    }

    // 4. Overall lowest entry price or remaining best ₦/GB fill to 8 cards
    final overallValue = candidates.where((p) => !used.contains(p.code)).toList()..sort(byValueAsc);
    if (picks.length < 7 && overallValue.isNotEmpty) {
      addPick(overallValue.first, 'hot_best_value');
    }

    final cheapest = pool.where((p) => p.dataMb > 0 && p.price > 0 && !used.contains(p.code)).toList()..sort(byPriceAsc);
    if (cheapest.isNotEmpty && picks.length < 8) {
      addPick(cheapest.first, 'hot_lowest_price');
    }

    // Guarantee Weekly deals sit first (sorted by least ₦/GB), followed by remaining least ₦/GB,
    // with the tiny entry-price card last.
    picks.sort((a, b) {
      final aLow = a.$2 == 'hot_lowest_price' ? 1 : 0;
      final bLow = b.$2 == 'hot_lowest_price' ? 1 : 0;
      if (aLow != bLow) return aLow - bLow;
      final aWk = isWeekly(a.$1) ? 0 : 1;
      final bWk = isWeekly(b.$1) ? 0 : 1;
      if (aWk != bWk) return aWk - bWk;
      return byValueAsc(a.$1, b.$1);
    });

    return picks.take(8).toList();
  }

  String _shortPlanType(_IndexedPackage item) {
    final dt = item.dataType;
    final n = item.name.toLowerCase();
    if (dt.contains('sme') || n.contains('sme')) return 'SME';
    if (dt.contains('awoof') || n.contains('awoof')) return 'Awoof';
    if (dt.contains('direct') || n.contains('direct')) return 'Direct';
    if (dt.contains('gifting') || n.contains('gifting')) return 'Gifting';
    return '';
  }

  String _tagLabel(BuildContext context, String tag) {
    switch (tag) {
      case 'Hot':
        return context.tr('cat_hot');
      case 'All':
        return context.tr('all');
      case 'Daily':
        return context.tr('filter_daily');
      case 'Weekly':
        return context.tr('filter_weekly');
      case 'Monthly':
        return context.tr('filter_monthly');
      default:
        return tag;
    }
  }

  List<(_PackageSort, String)> _sortOptions(BuildContext context) => [
        (_PackageSort.defaultOrder, context.tr('sort_default')),
        (_PackageSort.priceLow, context.tr('sort_price_asc')),
        (_PackageSort.priceHigh, context.tr('sort_price_desc')),
        if (_hasDataSizes) (_PackageSort.dataHigh, context.tr('sort_data_desc')),
        if (_hasDataSizes) (_PackageSort.dataLow, context.tr('sort_data_asc')),
        if (_hasDataSizes) (_PackageSort.bestValue, context.tr('sort_best_value')),
        if (_hasDurations) (_PackageSort.durationShort, context.tr('sort_dur_asc')),
        if (_hasDurations) (_PackageSort.durationLong, context.tr('sort_dur_desc')),
      ];

  void _applyPricePreset(double? minVal, double? maxVal) {
    if (_maxCatalogPrice <= _minCatalogPrice) return;
    setState(() {
      if (minVal == null && maxVal == null) {
        _priceRange = RangeValues(_minCatalogPrice, _maxCatalogPrice);
      } else {
        final s = (minVal ?? _minCatalogPrice).clamp(_minCatalogPrice, _maxCatalogPrice);
        final e = (maxVal ?? _maxCatalogPrice).clamp(s, _maxCatalogPrice);
        _priceRange = RangeValues(s, e);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final maxH = MediaQuery.of(context).size.height * 0.90;
    final filters = _filterTags;
    final baseFiltered = _filteredPackages;
    final isHotTab = _activeFilter == 'Hot' && _hasDataSizes;
    final hotDeals = isHotTab ? _curateHotDeals(baseFiltered) : const <(_IndexedPackage, String)>[];
    final filtered = baseFiltered;
    final advCount = _activeAdvancedFilterCount;
    final hasAnyResettable = advCount > 0 ||
        _query.isNotEmpty ||
        _activeFilter != 'All' ||
        _sort != _PackageSort.defaultOrder;

    final chipBg = isDark ? Colors.white.withValues(alpha: 0.06) : Colors.grey.shade100;
    final chipText = isDark ? Colors.white70 : AppColors.textDark;
    final borderSubtle = isDark ? Colors.white10 : Colors.grey.shade200;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141B17) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            context.tr('packages_shown', {
                              'shown': '${isHotTab ? hotDeals.length : filtered.length}',
                              'total': '${_indexed.length}',
                            }),
                            style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                          ),
                        ],
                      ),
                    ),
                    if (hasAnyResettable)
                      TextButton(
                        onPressed: _resetAllFilters,
                        child: Text(
                          context.tr('reset'),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.errorRed),
                        ),
                      ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(LucideIcons.x),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: context.tr('search_pkg_hint'),
                          prefixIcon: const Icon(LucideIcons.search, size: 18),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(LucideIcons.x, size: 16),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: chipBg,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    if (_hasDataSizes || _hasDurations || _priceRange != null) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setState(() => _showFiltersPanel = !_showFiltersPanel),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: (_showFiltersPanel || advCount > 0)
                                ? AppColors.primaryForest
                                : chipBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: (_showFiltersPanel || advCount > 0)
                                  ? AppColors.primaryForest
                                  : borderSubtle,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.slidersHorizontal,
                                size: 15,
                                color: (_showFiltersPanel || advCount > 0) ? Colors.white : chipText,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                advCount > 0 ? '${context.tr('filters')} ($advCount)' : context.tr('filters'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: (_showFiltersPanel || advCount > 0) ? Colors.white : chipText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Quick plan-type & duration chips
              if (filters.length > 2) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: filters.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final tag = filters[idx];
                      final isHotChip = tag == 'Hot';
                      final selected = _activeFilter == tag;
                      final hotTintFg = isDark ? AppColors.accentLime : AppColors.primaryForest;
                      return ChoiceChip(
                        showCheckmark: false,
                        avatar: isHotChip
                            ? Icon(
                                LucideIcons.flame,
                                size: 13.5,
                                color: selected ? AppColors.accentLime : hotTintFg,
                              )
                            : null,
                        label: Text(_tagLabel(context, tag)),
                        selected: selected,
                        onSelected: (_) => setState(() {
                          _hasUserChangedFilter = true;
                          _activeFilter = tag;
                        }),
                        selectedColor: AppColors.primaryForest,
                        backgroundColor: isHotChip
                            ? AppColors.primaryForest.withValues(alpha: isDark ? 0.24 : 0.08)
                            : chipBg,
                        labelStyle: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isHotChip ? FontWeight.w800 : FontWeight.w600,
                          color: selected
                              ? Colors.white
                              : (isHotChip ? hotTintFg : chipText),
                        ),
                        side: isHotChip && !selected
                            ? BorderSide(
                                color: (isDark ? AppColors.accentLime : AppColors.primaryForest)
                                    .withValues(alpha: 0.45),
                              )
                            : BorderSide.none,
                        visualDensity: VisualDensity.compact,
                      );
                    },
                  ),
                ),
              ],

              // Sort bar
              const SizedBox(height: 8),
              SizedBox(
                height: 32,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: _sortOptions(context).length + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    if (idx == 0) {
                      return Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(LucideIcons.arrowUpDown, size: 13, color: AppColors.textGrey),
                            const SizedBox(width: 4),
                            Text(
                              context.tr('sort_label'),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textGrey),
                            ),
                          ],
                        ),
                      );
                    }
                    final opt = _sortOptions(context)[idx - 1];
                    final active = _sort == opt.$1;
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _sort = opt.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active
                              ? (isDark ? const Color(0xFF1F4E3A) : AppColors.primaryForest.withValues(alpha: 0.12))
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: active ? AppColors.primaryForest : borderSubtle,
                          ),
                        ),
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                            color: active
                                ? (isDark ? const Color(0xFF6EE7B7) : AppColors.primaryForest)
                                : chipText,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Expandable Advanced Filters Panel (Quantity, Price Range, Duration)
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                child: _showFiltersPanel
                    ? Container(
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1B2420) : const Color(0xFFF6F8F7),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderSubtle),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_hasDataSizes) ...[
                              _sectionHeader(context.tr('data_size_label'), chipText),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final item in const [
                                    (_DataSizeRange.any, 'Any Size'),
                                    (_DataSizeRange.under500Mb, '< 500 MB'),
                                    (_DataSizeRange.from500MbTo2Gb, '500 MB – 2 GB'),
                                    (_DataSizeRange.from2GbTo5Gb, '2 – 5 GB'),
                                    (_DataSizeRange.from5GbTo20Gb, '5 – 20 GB'),
                                    (_DataSizeRange.over20Gb, '20 GB+'),
                                  ])
                                    _miniChoice(
                                      label: item.$2,
                                      selected: _dataRange == item.$1,
                                      isDark: isDark,
                                      chipBg: chipBg,
                                      chipText: chipText,
                                      onTap: () => setState(() => _dataRange = item.$1),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (_hasDurations) ...[
                              _sectionHeader(context.tr('duration_label'), chipText),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final item in const [
                                    (_DurationFilter.any, 'Any'),
                                    (_DurationFilter.upTo1Day, '≤ 1 Day'),
                                    (_DurationFilter.from2To7Days, '2 – 7 Days'),
                                    (_DurationFilter.upTo14Days, '14 Days'),
                                    (_DurationFilter.monthly30Days, '30 Days'),
                                    (_DurationFilter.over30Days, '> 30 Days'),
                                  ])
                                    _miniChoice(
                                      label: item.$2,
                                      selected: _durationFilter == item.$1,
                                      isDark: isDark,
                                      chipBg: chipBg,
                                      chipText: chipText,
                                      onTap: () => setState(() => _durationFilter = item.$1),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (_priceRange != null && _maxCatalogPrice > _minCatalogPrice) ...[
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _sectionHeader(context.tr('price_range_label'), chipText),
                                  Text(
                                    '${CurrencyFormatter.format(_priceRange!.start)} – ${CurrencyFormatter.format(_priceRange!.end)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDark ? const Color(0xFF6EE7B7) : AppColors.primaryForest,
                                    ),
                                  ),
                                ],
                              ),
                              RangeSlider(
                                values: _priceRange!,
                                min: _minCatalogPrice,
                                max: _maxCatalogPrice,
                                activeColor: AppColors.primaryForest,
                                inactiveColor: borderSubtle,
                                onChanged: (v) => setState(() => _priceRange = v),
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _miniChoice(
                                    label: 'Any Price',
                                    selected: !_isPriceRangeActive,
                                    isDark: isDark,
                                    chipBg: chipBg,
                                    chipText: chipText,
                                    onTap: () => _applyPricePreset(null, null),
                                  ),
                                  _miniChoice(
                                    label: '≤ ₦500',
                                    selected: _isPriceRangeActive && _priceRange!.start <= _minCatalogPrice + 0.5 && (_priceRange!.end - 500).abs() < 1,
                                    isDark: isDark,
                                    chipBg: chipBg,
                                    chipText: chipText,
                                    onTap: () => _applyPricePreset(_minCatalogPrice, 500),
                                  ),
                                  _miniChoice(
                                    label: '₦500 – ₦1.5k',
                                    selected: _isPriceRangeActive && (_priceRange!.start - 500).abs() < 1 && (_priceRange!.end - 1500).abs() < 1,
                                    isDark: isDark,
                                    chipBg: chipBg,
                                    chipText: chipText,
                                    onTap: () => _applyPricePreset(500, 1500),
                                  ),
                                  _miniChoice(
                                    label: '₦1.5k – ₦5k',
                                    selected: _isPriceRangeActive && (_priceRange!.start - 1500).abs() < 1 && (_priceRange!.end - 5000).abs() < 1,
                                    isDark: isDark,
                                    chipBg: chipBg,
                                    chipText: chipText,
                                    onTap: () => _applyPricePreset(1500, 5000),
                                  ),
                                  _miniChoice(
                                    label: '> ₦5k',
                                    selected: _isPriceRangeActive && (_priceRange!.start - 5000).abs() < 1 && _priceRange!.end >= _maxCatalogPrice - 0.5,
                                    isDark: isDark,
                                    chipBg: chipBg,
                                    chipText: chipText,
                                    onTap: () => _applyPricePreset(5000, _maxCatalogPrice),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),

              const SizedBox(height: 10),
              const Divider(height: 1),
              Flexible(
                child: filtered.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(LucideIcons.searchX, size: 36, color: AppColors.textGrey),
                            const SizedBox(height: 8),
                            Text(context.tr('no_packages_match'), style: const TextStyle(color: AppColors.textGrey)),
                            if (hasAnyResettable) ...[
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _resetAllFilters,
                                icon: const Icon(LucideIcons.rotateCcw, size: 14),
                                label: Text(context.tr('reset_filters')),
                              ),
                            ],
                          ],
                        ),
                      )
                    : isHotTab
                        ? _buildHotDealsGrid(context, hotDeals, isDark)
                        : ListView.separated(
                        padding: const EdgeInsets.all(14),
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final item = filtered[idx];
                          final pkg = item.raw;
                          final code = item.code;
                          final name = item.name;
                          final price = item.price;
                          final cashback = (pkg['cashback_amount'] as num?)?.toDouble() ?? 0.0;
                          final isSelected = widget.selectedCode != null && widget.selectedCode == code;

                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => Navigator.pop(context, pkg),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.primaryForest.withValues(alpha: 0.1)
                                    : (isDark ? Colors.white.withValues(alpha: 0.04) : Colors.grey.shade50),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.primaryForest
                                      : (isDark ? Colors.white10 : Colors.grey.shade200),
                                  width: isSelected ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                                        ),
                                        if (item.valueLabel != '—' || item.durationLabel.isNotEmpty || cashback > 0 || item.pricePerGb != null) ...[
                                          const SizedBox(height: 5),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              if (item.valueLabel != '—')
                                                _metaBadge(
                                                  item.valueLabel,
                                                  isDark ? const Color(0xFF232833) : const Color(0xFFEDF2F7),
                                                  isDark ? const Color(0xFFCBD5E1) : AppColors.textDark,
                                                ),
                                              if (item.durationLabel.isNotEmpty)
                                                _metaBadge(
                                                  item.durationLabel,
                                                  isDark ? const Color(0xFF1E293B) : const Color(0xFFE0F2FE),
                                                  isDark ? const Color(0xFF93C5FD) : const Color(0xFF0369A1),
                                                ),
                                              if (item.pricePerGb != null && item.dataMb >= 100)
                                                _metaBadge(
                                                  '₦${item.pricePerGb!.round()}/GB',
                                                  isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
                                                  AppColors.textGrey,
                                                ),
                                              if (cashback > 0)
                                                _metaBadge(
                                                  context.tr('cashback_plus', {'amt': cashback.toStringAsFixed(cashback == cashback.roundToDouble() ? 0 : 2)}),
                                                  AppColors.successGreen.withValues(alpha: 0.12),
                                                  AppColors.successGreen,
                                                  bold: true,
                                                ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        CurrencyFormatter.format(price),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: isSelected
                                              ? (isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest)
                                              : (isDark ? Colors.white : AppColors.textDark),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (isSelected) ...[
                                    const SizedBox(width: 8),
                                    const Icon(LucideIcons.checkCircle2, color: AppColors.primaryForest, size: 18),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHotDealsGrid(
    BuildContext context,
    List<(_IndexedPackage item, String badgeKey)> deals,
    bool isDark,
  ) {
    final screenW = MediaQuery.of(context).size.width;
    final cols = screenW >= 560 ? 3 : 2;
    final brandAccent = isDark ? AppColors.accentLime : AppColors.primaryForest;
    final brandGreenText = isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest;

    return LayoutBuilder(
      builder: (_, __) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Icon(LucideIcons.sparkles, size: 15, color: brandAccent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.tr('hot_deals_sub'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? const Color(0xFFB5C4BD) : AppColors.textGrey,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: deals.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 164,
                ),
                itemBuilder: (_, idx) {
                  final deal = deals[idx];
                  final item = deal.$1;
                  final badgeKey = deal.$2;
                  final pkg = item.raw;
                  final cashback = (pkg['cashback_amount'] as num?)?.toDouble() ?? 0.0;
                  final isSelected = widget.selectedCode != null && widget.selectedCode == item.code;
                  final planType = _shortPlanType(item);

                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(context, pkg),
                    child: Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isSelected
                              ? [
                                  AppColors.primaryForest.withValues(alpha: isDark ? 0.55 : 0.14),
                                  AppColors.primaryForest.withValues(alpha: isDark ? 0.25 : 0.05),
                                ]
                              : (isDark
                                  ? [const Color(0xFF17221E), const Color(0xFF121916)]
                                  : [const Color(0xFFF6FBF8), Colors.white]),
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected
                              ? (isDark ? AppColors.accentLime : AppColors.primaryForest)
                              : (isDark ? const Color(0xFF283C33) : const Color(0xFFD0E3D9)),
                          width: isSelected ? 1.8 : 1.1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? AppColors.primaryForest.withValues(alpha: 0.65)
                                        : AppColors.primaryForest.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    context.tr(badgeKey),
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w900,
                                      color: brandAccent,
                                      letterSpacing: 0.35,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              if (isSelected) ...[
                                const Spacer(),
                                Icon(
                                  LucideIcons.checkCircle2,
                                  color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                                  size: 16,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            item.valueLabel != '—' ? item.valueLabel : item.name,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: isDark ? Colors.white : AppColors.textDark,
                              height: 1.0,
                              letterSpacing: -0.3,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 7),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              if (item.durationLabel.isNotEmpty)
                                _metaBadge(
                                  item.durationLabel,
                                  isDark ? const Color(0xFF1F332B) : const Color(0xFFE6F4EC),
                                  isDark ? const Color(0xFFA7F3D0) : const Color(0xFF065F46),
                                ),
                              if (planType.isNotEmpty)
                                _metaBadge(
                                  planType,
                                  isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                                  isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                                ),
                            ],
                          ),
                          const Spacer(),
                          if (item.pricePerGb != null && item.dataMb >= 100)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                '₦${item.pricePerGb!.round()}/GB',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? const Color(0xFF8FA69B) : AppColors.textGrey,
                                ),
                              ),
                            ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Text(
                                  CurrencyFormatter.format(item.price),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    color: brandGreenText,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (cashback > 0)
                                Text(
                                  '+₦${cashback.toStringAsFixed(cashback == cashback.roundToDouble() ? 0 : 2)}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: isDark ? AppColors.accentLime : AppColors.successGreen,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionHeader(String text, Color color) {
    return Text(
      text,
      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
    );
  }

  Widget _miniChoice({
    required String label,
    required bool selected,
    required bool isDark,
    required Color chipBg,
    required Color chipText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryForest : chipBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.primaryForest : (isDark ? Colors.white12 : Colors.grey.shade300),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : chipText,
          ),
        ),
      ),
    );
  }

  Widget _metaBadge(String text, Color bg, Color fg, {bool bold = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: bold ? FontWeight.bold : FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
