import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/package_catalog_service.dart';
import 'package:mspay/core/services/pricing_service.dart';
import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/package_value_utils.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:provider/provider.dart';
import 'admin_excel_table.dart';
import 'admin_referral_settings_card.dart';

class _PricingTableRow {
  final String providerCode;
  final String serviceType;
  final String serviceId;
  final String packageCode;
  final String packageName;
  final String valueLabel;
  final double valueSort;
  final String searchBlob;
  final double basePrice;
  final double markupAmount;
  final double finalPrice;
  final double cashbackAmount;
  final PackagePricingRule? appliedRule;
  final PackagePricingRule? exactRule;
  final bool isVariableAmount;

  const _PricingTableRow({
    required this.providerCode,
    required this.serviceType,
    required this.serviceId,
    required this.packageCode,
    required this.packageName,
    required this.valueLabel,
    required this.valueSort,
    required this.searchBlob,
    required this.basePrice,
    required this.markupAmount,
    required this.finalPrice,
    required this.cashbackAmount,
    this.appliedRule,
    this.exactRule,
    this.isVariableAmount = false,
  });

  String get statusLabel {
    if (exactRule != null) return 'Custom';
    if (appliedRule != null) return 'Inherited';
    return 'Default';
  }

  String get markupLabel {
    if (appliedRule == null ||
        appliedRule!.markupType == 'none' ||
        appliedRule!.markupValue <= 0) {
      return 'Base Price';
    }
    return appliedRule!.markupLabel;
  }

  String get ruleSourceHint {
    if (appliedRule == null) return '';
    if (exactRule != null) return 'Package';
    if (appliedRule!.serviceId != '*' && appliedRule!.packageCode == '*') {
      return 'Biller';
    }
    return 'Service';
  }
}

/// Pricing & Vending Rules tab powered by:
/// - Shared persistent cache + Supabase Realtime watcher ([PackageCatalogService])
/// - Dual-provider catalog support (BOTH ClubKonnect & VTPass side by side)
/// - Full-space reusable [AdminExcelTable] with drag-to-resize columns & modal editing
class AdminPricingTab extends StatefulWidget {
  final TextEditingController electricityFeeController;
  final TextEditingController cableFeeController;
  final TextEditingController transferFeeController;
  final TextEditingController pointsRateController;
  final TextEditingController airtimeMarkupPercentController;
  final TextEditingController airtimeMarkupFlatController;
  final TextEditingController dataMarkupPercentController;
  final TextEditingController dataMarkupFlatController;
  final TextEditingController cableMarkupPercentController;
  final TextEditingController cableMarkupFlatController;
  final TextEditingController electricityMarkupPercentController;
  final TextEditingController electricityMarkupFlatController;
  final TextEditingController airtimeMtnAdminController;
  final TextEditingController airtimeGloAdminController;
  final TextEditingController airtime9mobileAdminController;
  final TextEditingController airtimeAirtelAdminController;
  final TextEditingController dataMtnAdminController;
  final TextEditingController dataGloAdminController;
  final TextEditingController data9mobileAdminController;
  final TextEditingController dataAirtelAdminController;
  final TextEditingController electricityAdminController;
  final TextEditingController cableAdminController;
  final TextEditingController disbursementProviderFeeController;
  final TextEditingController disbursementBusinessFeeController;
  final TextEditingController disbursementAccountHolderFeeController;

  const AdminPricingTab({
    super.key,
    required this.electricityFeeController,
    required this.cableFeeController,
    required this.transferFeeController,
    required this.pointsRateController,
    required this.airtimeMarkupPercentController,
    required this.airtimeMarkupFlatController,
    required this.dataMarkupPercentController,
    required this.dataMarkupFlatController,
    required this.cableMarkupPercentController,
    required this.cableMarkupFlatController,
    required this.electricityMarkupPercentController,
    required this.electricityMarkupFlatController,
    required this.airtimeMtnAdminController,
    required this.airtimeGloAdminController,
    required this.airtime9mobileAdminController,
    required this.airtimeAirtelAdminController,
    required this.dataMtnAdminController,
    required this.dataGloAdminController,
    required this.data9mobileAdminController,
    required this.dataAirtelAdminController,
    required this.electricityAdminController,
    required this.cableAdminController,
    required this.disbursementProviderFeeController,
    required this.disbursementBusinessFeeController,
    required this.disbursementAccountHolderFeeController,
  });

  @override
  State<AdminPricingTab> createState() => _AdminPricingTabState();
}

class _AdminPricingTabState extends State<AdminPricingTab> {
  static const List<String> _services = [
    'All',
    'Data',
    'Airtime',
    'Electricity',
    'Cable TV',
    'Betting',
    'Smile',
    'WAEC',
    'JAMB',
  ];

  static const Map<String, List<String>> _subProviders = {
    'All': ['*'],
    'Airtime': ['*', 'mtn', 'airtel', 'glo', '9mobile'],
    'Data': ['*', 'mtn', 'airtel', 'glo', '9mobile'],
    'Electricity': [
      '*',
      'abuja-electric',
      'ikeja-electric',
      'eko-electric',
      'ibadan-electric',
      'kano-electric',
      'port-harcourt',
      'jos-electric',
      'kaduna-electric',
      'enugu-electric',
      'benin-electric',
      'yola-electric',
      'aba-electric',
    ],
    'Cable TV': ['*', 'dstv', 'gotv', 'startimes'],
    'Betting': [
      '*',
      'sportybet',
      'betking',
      '1xbet',
      'betway',
      'nairabet',
      'merrybet',
    ],
    'Smile': ['*', 'smile-direct'],
    'WAEC': ['*', 'waec'],
    'JAMB': ['*', 'jamb'],
  };

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _unlockFeeController = TextEditingController();

  bool _isInitialized = false;
  bool _isLoadingRules = false;
  bool _customRulesOnly = false;
  bool _didAutoSyncEmpty = false;

  String _selectedProvider = '*'; // '*', 'clubkonnect', 'vtpass'
  String _selectedService = 'Data';
  String _selectedServiceId = '*';

  List<PackagePricingRule> _rules = [];
  List<_PricingTableRow> _rows = [];

  @override
  void initState() {
    super.initState();
    PackageCatalogService.version.addListener(_onCatalogChanged);
    PackageCatalogService.lastServerNotice.addListener(_onServerNotice);
    _bootstrap();
  }

  @override
  void dispose() {
    PackageCatalogService.version.removeListener(_onCatalogChanged);
    PackageCatalogService.lastServerNotice.removeListener(_onServerNotice);
    _searchController.dispose();
    _unlockFeeController.dispose();
    super.dispose();
  }

  void _onCatalogChanged() {
    if (!mounted) return;
    _rebuildRows();
  }

  void _onServerNotice() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _bootstrap() async {
    await PackageCatalogService.init();
    await _loadRules();
    _rebuildRows();

    // If the shared server cache is still empty (first run), automatically sync both providers once.
    if (PackageCatalogService.packages.isEmpty && !_didAutoSyncEmpty) {
      _didAutoSyncEmpty = true;
      unawaited(_triggerServerSync());
    }
  }

  void _initFromProvider(WalletProvider wp) {
    if (_isInitialized) return;
    _unlockFeeController.text = wp.budgetUnlockFeePct.toStringAsFixed(2);
    widget.electricityFeeController.text = wp.electricityFee.toStringAsFixed(2);
    widget.cableFeeController.text = wp.cableFee.toStringAsFixed(2);
    widget.transferFeeController.text = wp.transferFee.toStringAsFixed(2);
    widget.pointsRateController.text = (wp.pointsRate * 100).toStringAsFixed(1);
    widget.airtimeMarkupPercentController.text = wp.airtimeMarkupPercent.toStringAsFixed(2);
    widget.airtimeMarkupFlatController.text = wp.airtimeMarkupFlat.toStringAsFixed(2);
    widget.dataMarkupPercentController.text = wp.dataMarkupPercent.toStringAsFixed(2);
    widget.dataMarkupFlatController.text = wp.dataMarkupFlat.toStringAsFixed(2);
    widget.cableMarkupPercentController.text = wp.cableMarkupPercent.toStringAsFixed(2);
    widget.cableMarkupFlatController.text = wp.cableMarkupFlat.toStringAsFixed(2);
    widget.electricityMarkupPercentController.text = wp.electricityMarkupPercent.toStringAsFixed(2);
    widget.electricityMarkupFlatController.text = wp.electricityMarkupFlat.toStringAsFixed(2);
    widget.airtimeMtnAdminController.text = wp.airtimeMtnAdminShare.toStringAsFixed(2);
    widget.airtimeGloAdminController.text = wp.airtimeGloAdminShare.toStringAsFixed(2);
    widget.airtime9mobileAdminController.text = wp.airtime9mobileAdminShare.toStringAsFixed(2);
    widget.airtimeAirtelAdminController.text = wp.airtimeAirtelAdminShare.toStringAsFixed(2);
    widget.dataMtnAdminController.text = wp.dataMtnAdminShare.toStringAsFixed(2);
    widget.dataGloAdminController.text = wp.dataGloAdminShare.toStringAsFixed(2);
    widget.data9mobileAdminController.text = wp.data9mobileAdminShare.toStringAsFixed(2);
    widget.dataAirtelAdminController.text = wp.dataAirtelAdminShare.toStringAsFixed(2);
    widget.electricityAdminController.text = wp.electricityAdminShare.toStringAsFixed(4);
    widget.cableAdminController.text = wp.cableAdminShare.toStringAsFixed(2);
    widget.disbursementProviderFeeController.text = wp.disbursementProviderFee.toStringAsFixed(2);
    widget.disbursementBusinessFeeController.text = wp.disbursementBusinessFee.toStringAsFixed(2);
    widget.disbursementAccountHolderFeeController.text = wp.disbursementAccountHolderFee.toStringAsFixed(2);
    _isInitialized = true;
  }

  String get _activeGatewayCode {
    final active = ProviderRouterService.activeVendingGateway.toLowerCase();
    return active == 'disabled' ? 'clubkonnect' : active;
  }

  String _formatProvider(String code) {
    if (code == '*' || code.isEmpty) return 'All Providers';
    if (code == 'clubkonnect') return 'ClubKonnect';
    if (code == 'vtpass') return 'VTPass';
    return code.toUpperCase();
  }

  String _formatBiller(String id) {
    if (id == '*' || id.isEmpty) return 'All Billers';
    return id.replaceAll('-', ' ').toUpperCase();
  }

  Future<void> _loadRules() async {
    if (mounted) setState(() => _isLoadingRules = true);
    try {
      await PricingService.refresh();
      if (mounted) {
        _rules = PricingService.rules;
        _rebuildRows();
      }
    } catch (e) {
      debugPrint('AdminPricingTab load rules error: $e');
    } finally {
      if (mounted) setState(() => _isLoadingRules = false);
    }
  }

  Future<void> _triggerServerSync({bool showToast = true}) async {
    final summary = await PackageCatalogService.syncBothProvidersOnServer(
      provider: _selectedProvider == '*' ? 'all' : _selectedProvider,
    );
    await _loadRules();
    if (!mounted || !showToast) return;
    if (summary != null) {
      final ck = summary.providers['clubkonnect'];
      final vtp = summary.providers['vtpass'];
      final parts = <String>[
        if (ck is Map) 'CK: ${ck['count']}',
        if (vtp is Map) 'VTP: ${vtp['count']}',
      ];
      _showSnack(
        'Synced ${summary.totalFetched} packages (${parts.join(' • ')}) — +${summary.added} new, ${summary.updated} updated, ${summary.removed} removed.',
      );
    } else {
      _showSnack('Could not sync upstream provider catalogs right now.', isError: true);
    }
  }

  PackagePricingRule? _findExactRule({
    required String providerCode,
    required String serviceType,
    required String serviceId,
    required String packageCode,
  }) {
    for (final r in _rules) {
      if (r.providerCode.toLowerCase() == providerCode.toLowerCase() &&
          r.serviceType.toLowerCase() == serviceType.toLowerCase() &&
          r.serviceId.toLowerCase() == serviceId.toLowerCase() &&
          r.packageCode == packageCode) {
        return r;
      }
    }
    return null;
  }

  void _rebuildRows() {
    final List<_PricingTableRow> built = [];
    final Set<String> seenKeys = {};

    // 1. Add ALL cached packages matching the current filters (covers BOTH ClubKonnect & VTPass!)
    for (final pkg in PackageCatalogService.packages) {
      if (!pkg.isAvailable) continue;
      if (_selectedProvider != '*' && pkg.providerCode != _selectedProvider) {
        continue;
      }
      if (_selectedService != 'All' &&
          pkg.serviceType.toLowerCase() != _selectedService.toLowerCase()) {
        continue;
      }
      if (_selectedServiceId != '*' &&
          pkg.serviceId.toLowerCase() != _selectedServiceId.toLowerCase()) {
        continue;
      }

      final resolved = PricingService.resolve(
        basePrice: pkg.baseAmount,
        serviceType: pkg.serviceType,
        serviceId: pkg.serviceId,
        packageCode: pkg.packageCode,
        providerCode: pkg.providerCode,
      );
      final exact = _findExactRule(
            providerCode: pkg.providerCode,
            serviceType: pkg.serviceType,
            serviceId: pkg.serviceId,
            packageCode: pkg.packageCode,
          ) ??
          _findExactRule(
            providerCode: '*',
            serviceType: pkg.serviceType,
            serviceId: pkg.serviceId,
            packageCode: pkg.packageCode,
          );

      final rowKey =
          '${pkg.providerCode}|${pkg.serviceType}|${pkg.serviceId}|${pkg.packageCode}'
              .toLowerCase();
      seenKeys.add(rowKey);
      final vInfo = PackageValueUtils.extract(
        serviceType: pkg.serviceType,
        packageName: pkg.packageName,
        packageCode: pkg.packageCode,
        baseAmount: pkg.baseAmount,
      );
      built.add(
        _PricingTableRow(
          providerCode: pkg.providerCode,
          serviceType: pkg.serviceType,
          serviceId: pkg.serviceId,
          packageCode: pkg.packageCode,
          packageName: pkg.packageName,
          valueLabel: vInfo.label,
          valueSort: vInfo.sortValue,
          searchBlob:
              '${pkg.packageName} ${pkg.packageCode} ${pkg.serviceType} ${pkg.serviceId} ${pkg.providerCode} ${vInfo.label} ${vInfo.searchTokens}'
                  .toLowerCase(),
          basePrice: pkg.baseAmount,
          markupAmount: resolved.markupAmount,
          finalPrice: resolved.finalPrice,
          cashbackAmount: resolved.cashbackAmount,
          appliedRule: resolved.appliedRule,
          exactRule: exact,
        ),
      );
    }

    // 2. Include matching saved rules (service/biller defaults or custom entries)
    for (final rule in _rules) {
      if (_selectedProvider != '*' &&
          rule.providerCode != '*' &&
          rule.providerCode != _selectedProvider) {
        continue;
      }
      if (_selectedService != 'All' &&
          rule.serviceType.toLowerCase() != _selectedService.toLowerCase()) {
        continue;
      }
      if (_selectedServiceId != '*' &&
          rule.serviceId != '*' &&
          rule.serviceId.toLowerCase() != _selectedServiceId.toLowerCase()) {
        continue;
      }

      final rowKey =
          '${rule.providerCode}|${rule.serviceType}|${rule.serviceId}|${rule.packageCode}'
              .toLowerCase();
      if (seenKeys.contains(rowKey)) continue;
      seenKeys.add(rowKey);

      final isBlanket = rule.packageCode == '*';
      final sampleBase = isBlanket ? 1000.0 : 0.0;
      final markup = rule.computeMarkup(sampleBase);
      final cashback = rule.computeCashback(sampleBase);
      final displayName = rule.packageName.isNotEmpty
          ? rule.packageName
          : (isBlanket ? 'All Packages (Default Rule)' : rule.packageCode);
      final vInfo = PackageValueUtils.extract(
        serviceType: rule.serviceType,
        packageName: displayName,
        packageCode: rule.packageCode,
        baseAmount: sampleBase,
      );
      built.add(
        _PricingTableRow(
          providerCode: rule.providerCode,
          serviceType: rule.serviceType,
          serviceId: rule.serviceId,
          packageCode: rule.packageCode,
          packageName: displayName,
          valueLabel: vInfo.label,
          valueSort: vInfo.sortValue,
          searchBlob:
              '$displayName ${rule.packageCode} ${rule.serviceType} ${rule.serviceId} ${rule.providerCode} ${vInfo.label} ${vInfo.searchTokens}'
                  .toLowerCase(),
          basePrice: sampleBase,
          markupAmount: markup,
          finalPrice: sampleBase + markup,
          cashbackAmount: cashback,
          appliedRule: rule,
          exactRule: rule,
          isVariableAmount: isBlanket,
        ),
      );
    }

    // 3. Variable-amount services always expose a default row for quick editing
    if (_selectedService != 'All' &&
        (_selectedService == 'Airtime' ||
            _selectedService == 'Electricity' ||
            _selectedService == 'Betting' ||
            built.isEmpty)) {
      final hasDefaultRow = built.any((r) =>
          r.packageCode == '*' &&
          r.serviceType.toLowerCase() == _selectedService.toLowerCase() &&
          r.serviceId.toLowerCase() == _selectedServiceId.toLowerCase());
      if (!hasDefaultRow) {
        final targetProvider = _selectedProvider == '*' ? '*' : _selectedProvider;
        final resolved = PricingService.resolve(
          basePrice: 1000.0,
          serviceType: _selectedService,
          serviceId: _selectedServiceId,
          packageCode: '*',
          providerCode: targetProvider == '*' ? _activeGatewayCode : targetProvider,
        );
        final defName = _selectedServiceId == '*'
            ? 'All $_selectedService Billers (Service Default)'
            : '${_formatBiller(_selectedServiceId)} (Biller Default — ₦1,000 Preview)';
        final vInfo = PackageValueUtils.extract(
          serviceType: _selectedService,
          packageName: defName,
          baseAmount: 1000.0,
        );
        built.insert(
          0,
          _PricingTableRow(
            providerCode: targetProvider,
            serviceType: _selectedService,
            serviceId: _selectedServiceId,
            packageCode: '*',
            packageName: defName,
            valueLabel: vInfo.label,
            valueSort: vInfo.sortValue,
            searchBlob:
                '$defName * $_selectedService $_selectedServiceId $targetProvider ${vInfo.label} ${vInfo.searchTokens}'
                    .toLowerCase(),
            basePrice: 1000.0,
            markupAmount: resolved.markupAmount,
            finalPrice: resolved.finalPrice,
            cashbackAmount: resolved.cashbackAmount,
            appliedRule: resolved.appliedRule,
            exactRule: null,
            isVariableAmount: true,
          ),
        );
      }
    }

    _rows = built;
    if (mounted) setState(() {});
  }

  List<_PricingTableRow> _filteredRows() {
    final q = _searchController.text.trim().toLowerCase();
    final terms = q.isEmpty ? const <String>[] : q.split(RegExp(r'\s+'));
    return _rows.where((r) {
      if (_customRulesOnly && r.exactRule == null && r.appliedRule == null) {
        return false;
      }
      if (terms.isEmpty) return true;
      return terms.every((t) => r.searchBlob.contains(t));
    }).toList();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.errorRed : AppColors.primaryForest,
      ),
    );
  }

  Future<void> _openRowEditModal(_PricingTableRow row) async {
    final p = AdminTablePalette.of(context);
    final seedRule = row.exactRule ?? row.appliedRule;
    String scope = row.packageCode == '*'
        ? (row.serviceId == '*' ? 'service' : 'biller')
        : 'package';
    String providerCode = row.exactRule?.providerCode ?? row.providerCode;
    if (providerCode != 'clubkonnect' && providerCode != 'vtpass' && providerCode != '*') {
      providerCode = _activeGatewayCode;
    }
    String markupType = seedRule?.markupType ?? 'none';
    String cashbackType = seedRule?.cashbackType ?? 'fixed';
    final markupCtrl = TextEditingController(
      text: (seedRule?.markupValue ?? 0.0) == 0 ? '0' : seedRule!.markupValue.toString(),
    );
    final cashbackCtrl = TextEditingController(
      text: (seedRule?.cashbackAmount ?? 0.0) == 0 ? '0' : seedRule!.cashbackAmount.toString(),
    );
    bool isSaving = false;
    bool isDeleting = false;
    bool dialogClosed = false;

    void disposeDeferred(List<TextEditingController> ctrls) {
      Future.delayed(const Duration(milliseconds: 500), () {
        for (final c in ctrls) {
          c.dispose();
        }
      });
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final base = row.basePrice > 0 ? row.basePrice : 1000.0;
          final mVal = double.tryParse(markupCtrl.text.trim()) ?? 0.0;
          final cVal = double.tryParse(cashbackCtrl.text.trim()) ?? 0.0;
          final computedMarkup = markupType == 'percentage'
              ? base * mVal / 100.0
              : (markupType == 'fixed' ? mVal : 0.0);
          final computedCashback = cashbackType == 'percentage'
              ? base * cVal / 100.0
              : cVal;
          final finalPrice = base + computedMarkup;

          return Dialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: p.gridColor),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: p.headerBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(LucideIcons.slidersHorizontal, size: 18, color: p.mutedColor),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'View & Edit Package Pricing',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.titleColor),
                              ),
                              Text(
                                '${row.serviceType} • ${_formatBiller(row.serviceId)} • ${_formatProvider(row.providerCode)}',
                                style: TextStyle(fontSize: 12, color: p.mutedColor),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.headerBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.gridColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(row.packageName,
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: p.titleColor)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 16,
                            runSpacing: 6,
                            children: [
                              _kvMeta('Code', row.packageCode, p.mutedColor, p.titleColor),
                              _kvMeta(
                                row.isVariableAmount ? 'Preview Base' : 'Default Price',
                                CurrencyFormatter.format(base),
                                p.mutedColor,
                                p.titleColor,
                              ),
                              _kvMeta('Current Status', row.statusLabel, p.mutedColor,
                                  row.exactRule != null ? p.emerald : p.titleColor),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: providerCode,
                      dropdownColor: p.headerBg,
                      style: TextStyle(color: p.titleColor, fontSize: 13),
                      decoration: const InputDecoration(
                        labelText: 'Applies to Provider',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: '*', child: Text('All Providers (ClubKonnect & VTPass)')),
                        DropdownMenuItem(value: 'clubkonnect', child: Text('ClubKonnect Only')),
                        DropdownMenuItem(value: 'vtpass', child: Text('VTPass Only')),
                      ],
                      onChanged: (v) {
                        if (v != null) setModalState(() => providerCode = v);
                      },
                    ),
                    const SizedBox(height: 14),
                    Text('Apply Rule Scope',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.mutedColor)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (row.packageCode != '*') ('package', 'This Package Only'),
                        if (row.serviceId != '*') ('biller', 'All ${_formatBiller(row.serviceId)} Packages'),
                        ('service', 'All ${row.serviceType} Billers'),
                      ].map((entry) {
                        final active = scope == entry.$1;
                        return ChoiceChip(
                          showCheckmark: false,
                          label: Text(entry.$2),
                          selected: active,
                          onSelected: (_) => setModalState(() => scope = entry.$1),
                          selectedColor: AppColors.primaryForest,
                          backgroundColor: p.headerBg,
                          side: BorderSide(color: active ? const Color(0xFF3B8C6C) : p.gridColor),
                          labelStyle: TextStyle(
                            color: active ? Colors.white : p.titleColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Text('Interest / Markup Type',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.mutedColor)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: const [
                        ('none', 'None (Base Price)'),
                        ('percentage', 'Percentage (%)'),
                        ('fixed', 'Fixed Value (₦)'),
                      ].map((entry) {
                        final active = markupType == entry.$1;
                        return ChoiceChip(
                          showCheckmark: false,
                          label: Text(entry.$2),
                          selected: active,
                          onSelected: (_) => setModalState(() => markupType = entry.$1),
                          selectedColor: AppColors.primaryForest,
                          backgroundColor: p.headerBg,
                          side: BorderSide(color: active ? const Color(0xFF3B8C6C) : p.gridColor),
                          labelStyle: TextStyle(
                            color: active ? Colors.white : p.titleColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: markupCtrl,
                            enabled: markupType != 'none',
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setModalState(() {}),
                            style: TextStyle(
                              color: markupType == 'none' ? p.mutedColor : p.titleColor,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: InputDecoration(
                              labelText: markupType == 'percentage' ? 'Interest (%)' : 'Interest (₦)',
                              suffixText: markupType == 'percentage' ? '%' : '₦',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: cashbackCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setModalState(() {}),
                            style: TextStyle(color: p.titleColor, fontWeight: FontWeight.w600),
                            decoration: InputDecoration(
                              labelText: cashbackType == 'percentage' ? 'Cashback (%)' : 'Cashback (₦)',
                              suffixText: cashbackType == 'percentage' ? '%' : '₦',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text('Cashback Type:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.mutedColor)),
                        const SizedBox(width: 8),
                        for (final entry in const [
                          ('percentage', 'Percentage (%)'),
                          ('fixed', 'Fixed (₦)'),
                        ]) ...[
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(entry.$2),
                            selected: cashbackType == entry.$1,
                            onSelected: (_) => setModalState(() => cashbackType = entry.$1),
                            selectedColor: AppColors.primaryForest,
                            backgroundColor: p.headerBg,
                            side: BorderSide(color: cashbackType == entry.$1 ? const Color(0xFF3B8C6C) : p.gridColor),
                            labelStyle: TextStyle(
                              color: cashbackType == entry.$1 ? Colors.white : p.titleColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: p.headerBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.gridColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: _previewStat('Default', CurrencyFormatter.format(base), p.mutedColor, p.titleColor)),
                          Expanded(child: _previewStat('Interest', '+${CurrencyFormatter.format(computedMarkup)}', p.mutedColor, p.titleColor)),
                          Expanded(child: _previewStat('Customer Pays', CurrencyFormatter.format(finalPrice), p.mutedColor, p.titleColor, bold: true)),
                          Expanded(child: _previewStat('Cashback', '+${CurrencyFormatter.format(computedCashback)}', p.mutedColor, p.emerald, bold: true)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        if (row.exactRule != null)
                          TextButton.icon(
                            onPressed: isSaving || isDeleting
                                ? null
                                : () async {
                                    setModalState(() => isDeleting = true);
                                    try {
                                      await SupabaseService.client
                                          .from('package_pricing_rules')
                                          .delete()
                                          .eq('id', row.exactRule!.id);
                                      if (ctx.mounted) {
                                        dialogClosed = true;
                                        Navigator.pop(ctx);
                                      }
                                      await _loadRules();
                                      _showSnack('Reverted to default provider price.');
                                    } catch (e) {
                                      _showSnack('Failed to delete rule: $e', isError: true);
                                    } finally {
                                      if (!dialogClosed && ctx.mounted) {
                                        setModalState(() => isDeleting = false);
                                      }
                                    }
                                  },
                            icon: isDeleting
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                : Icon(LucideIcons.trash2, size: 15, color: p.redMuted),
                            label: Text('Reset Default', style: TextStyle(color: p.redMuted)),
                          ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text('Cancel', style: TextStyle(color: p.mutedColor)),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: isSaving || isDeleting
                              ? null
                              : () async {
                                  final m = double.tryParse(markupCtrl.text.trim()) ?? 0.0;
                                  final c = double.tryParse(cashbackCtrl.text.trim()) ?? 0.0;
                                  if (m < 0 || c < 0) {
                                    _showSnack('Values cannot be negative.', isError: true);
                                    return;
                                  }
                                  setModalState(() => isSaving = true);
                                  final targetServiceId = scope == 'service' ? '*' : row.serviceId;
                                  final targetPkgCode = scope == 'package' ? row.packageCode : '*';
                                  final targetPkgName = scope == 'package'
                                      ? row.packageName
                                      : (scope == 'biller'
                                          ? 'All ${_formatBiller(row.serviceId)} Packages'
                                          : 'All ${row.serviceType} Packages');

                                  try {
                                    await SupabaseService.client.from('package_pricing_rules').upsert({
                                      'provider_code': providerCode,
                                      'service_type': row.serviceType,
                                      'service_id': targetServiceId,
                                      'package_code': targetPkgCode,
                                      'package_name': targetPkgName,
                                      'markup_type': m == 0 ? 'none' : markupType,
                                      'markup_value': markupType == 'none' ? 0.0 : m,
                                      'cashback_type': cashbackType,
                                      'cashback_amount': c,
                                      'is_active': true,
                                      'updated_at': DateTime.now().toIso8601String(),
                                    }, onConflict: 'provider_code,service_type,service_id,package_code');
                                    if (ctx.mounted) {
                                      dialogClosed = true;
                                      Navigator.pop(ctx);
                                    }
                                    await _loadRules();
                                    _showSnack('Pricing rule saved.');
                                  } catch (e) {
                                    _showSnack('Failed to save rule: $e', isError: true);
                                  } finally {
                                    if (!dialogClosed && ctx.mounted) {
                                      setModalState(() => isSaving = false);
                                    }
                                  }
                                },
                          icon: isSaving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(LucideIcons.save, size: 15),
                          label: const Text('Save Rule'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryForest,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    disposeDeferred([markupCtrl, cashbackCtrl]);
  }

  Future<void> _openFeesAndUnlockModal(WalletProvider wp) async {
    final p = AdminTablePalette.of(context);
    bool isSaving = false;
    bool dialogClosed = false;
    String p2pFeeMode = wp.p2pTransferFeeMode;
    // Use isolated local controllers so the modal never collides with parent TextFields or disposes during pop animations
    final unlockCtrl = TextEditingController(text: wp.budgetUnlockFeePct.toStringAsFixed(2));
    final p2pFeeValueController = TextEditingController(
      text: wp.p2pTransferFeeValue > 0 ? wp.p2pTransferFeeValue.toString() : '0',
    );
    final elecFeeCtrl = TextEditingController(
      text: (double.tryParse(widget.electricityFeeController.text) ?? wp.electricityFee).toStringAsFixed(2),
    );
    final cableFeeCtrl = TextEditingController(
      text: (double.tryParse(widget.cableFeeController.text) ?? wp.cableFee).toStringAsFixed(2),
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final unlockPct = (double.tryParse(unlockCtrl.text.trim()) ?? 0.0).clamp(0.0, 50.0);
          final sampleReturn = 10000.0 * (1 - unlockPct / 100.0);
          final rawP2pVal = (double.tryParse(p2pFeeValueController.text.trim()) ?? 0.0).clamp(0.0, 50000.0);
          final sampleP2pFee = p2pFeeMode == 'percent'
              ? double.parse((10000.0 * rawP2pVal.clamp(0.0, 50.0) / 100.0).toStringAsFixed(2))
              : (p2pFeeMode == 'flat' ? double.parse(rawP2pVal.toStringAsFixed(2)) : 0.0);

          return Dialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: p.gridColor),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.settings2, size: 18, color: p.mutedColor),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Budget Unlock & Platform Fees',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.titleColor),
                          ),
                        ),
                        IconButton(
                          icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Budget Early-Unlock Deduction (%)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.mutedColor)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: unlockCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setModalState(() {}),
                      style: TextStyle(color: p.titleColor, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(
                        labelText: 'Deduction Percentage (0–50%)',
                        suffixText: '%',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: p.headerBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.gridColor),
                      ),
                      child: Text(
                        'Unlocking ₦10,000.00 deducts ${CurrencyFormatter.format(10000 - sampleReturn)} → returns ${CurrencyFormatter.format(sampleReturn)}.',
                        style: TextStyle(fontSize: 12, color: p.mutedColor),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text('Wallet-to-Wallet Transfer Fee (P2P)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.mutedColor)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in const [
                          ('none', 'Free (₦0)'),
                          ('flat', 'Flat Rate (₦)'),
                          ('percent', 'Percentage (%)'),
                        ])
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(entry.$2),
                            selected: p2pFeeMode == entry.$1,
                            selectedColor: AppColors.primaryForest,
                            backgroundColor: p.inputFill,
                            side: BorderSide(
                              color: p2pFeeMode == entry.$1 ? const Color(0xFF3B8C6C) : p.gridColor,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p2pFeeMode == entry.$1 ? Colors.white : p.titleColor,
                            ),
                            onSelected: (_) => setModalState(() => p2pFeeMode = entry.$1),
                          ),
                      ],
                    ),
                    if (p2pFeeMode != 'none') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: p2pFeeValueController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setModalState(() {}),
                        style: TextStyle(color: p.titleColor, fontWeight: FontWeight.w600),
                        decoration: InputDecoration(
                          labelText: p2pFeeMode == 'percent'
                              ? 'P2P Transfer Fee Percentage (0–50%)'
                              : 'P2P Transfer Flat Fee (₦)',
                          suffixText: p2pFeeMode == 'percent' ? '%' : '₦',
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: p.headerBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.gridColor),
                      ),
                      child: Text(
                        'Sending ₦10,000.00 charges ${CurrencyFormatter.format(sampleP2pFee)} fee → sender debited ${CurrencyFormatter.format(10000.0 + sampleP2pFee)}, recipient receives ₦10,000.00.',
                        style: TextStyle(fontSize: 12, color: p.mutedColor),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text('General Convenience Fees',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.mutedColor)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: elecFeeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: p.titleColor),
                      decoration: const InputDecoration(labelText: 'Electricity Convenience Fee (₦)', isDense: true),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: cableFeeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: p.titleColor),
                      decoration: const InputDecoration(labelText: 'Cable TV Convenience Fee (₦)', isDense: true),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () {
                            dialogClosed = true;
                            Navigator.pop(ctx);
                          },
                          child: Text('Cancel', style: TextStyle(color: p.mutedColor)),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  final pct = (double.tryParse(unlockCtrl.text.trim()) ?? 0.0)
                                      .clamp(0.0, 50.0);
                                  final maxP2p = p2pFeeMode == 'percent' ? 50.0 : 50000.0;
                                  final cleanP2pVal = p2pFeeMode == 'none'
                                      ? 0.0
                                      : (double.tryParse(p2pFeeValueController.text.trim()) ?? 0.0)
                                          .clamp(0.0, maxP2p);
                                  final elecFee = double.tryParse(elecFeeCtrl.text.trim()) ?? 150.0;
                                  final cableFee = double.tryParse(cableFeeCtrl.text.trim()) ?? 150.0;
                                  setModalState(() => isSaving = true);
                                  try {
                                    await SupabaseService.client.from('fees_config').upsert({
                                      'id': 'main',
                                      'budget_unlock_fee_pct': pct,
                                      'p2p_transfer_fee_mode': p2pFeeMode,
                                      'p2p_transfer_fee_value': cleanP2pVal,
                                      'electricity_fee': elecFee,
                                      'cable_fee': cableFee,
                                      'transfer_fee': double.tryParse(widget.transferFeeController.text) ?? 25.0,
                                      'points_rate': (double.tryParse(widget.pointsRateController.text) ?? 1.0) / 100.0,
                                      'disbursement_provider_fee': double.tryParse(widget.disbursementProviderFeeController.text) ?? 100.0,
                                      'disbursement_business_fee': double.tryParse(widget.disbursementBusinessFeeController.text) ?? 10.0,
                                      'disbursement_account_holder_fee': double.tryParse(widget.disbursementAccountHolderFeeController.text) ?? 10.0,
                                    });
                                    // Pop dialog BEFORE notifying parent Provider listeners to avoid _dependents.isEmpty assertion
                                    if (ctx.mounted) {
                                      dialogClosed = true;
                                      Navigator.pop(ctx);
                                    }
                                    _unlockFeeController.text = pct.toStringAsFixed(2);
                                    widget.electricityFeeController.text = elecFee.toStringAsFixed(2);
                                    widget.cableFeeController.text = cableFee.toStringAsFixed(2);
                                    await wp.fetchFeesConfig();
                                    _showSnack('Transfer, unlock, and platform fees saved.');
                                  } catch (e) {
                                    _showSnack('Failed to save fees: $e', isError: true);
                                  } finally {
                                    if (!dialogClosed && ctx.mounted) {
                                      setModalState(() => isSaving = false);
                                    }
                                  }
                                },
                          icon: isSaving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(LucideIcons.save, size: 15),
                          label: const Text('Save Fees'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryForest,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    Future.delayed(const Duration(milliseconds: 500), () {
      unlockCtrl.dispose();
      p2pFeeValueController.dispose();
      elecFeeCtrl.dispose();
      cableFeeCtrl.dispose();
    });
  }

  void _openNewDefaultRuleModal() {
    final svc = _selectedService == 'All' ? 'Data' : _selectedService;
    final svcId = _selectedService == 'All' ? '*' : _selectedServiceId;
    final defName = svcId == '*'
        ? 'All $svc Packages (Service Default)'
        : 'All ${_formatBiller(svcId)} Packages (Biller Default)';
    final vInfo = PackageValueUtils.extract(
      serviceType: svc,
      packageName: defName,
      baseAmount: 1000.0,
    );
    _openRowEditModal(
      _PricingTableRow(
        providerCode: _selectedProvider,
        serviceType: svc,
        serviceId: svcId,
        packageCode: '*',
        packageName: defName,
        valueLabel: vInfo.label,
        valueSort: vInfo.sortValue,
        searchBlob: '$defName * $svc $svcId $_selectedProvider ${vInfo.label} ${vInfo.searchTokens}'.toLowerCase(),
        basePrice: 1000.0,
        markupAmount: 0.0,
        finalPrice: 1000.0,
        cashbackAmount: 0.0,
        isVariableAmount: true,
      ),
    );
  }

  List<AdminExcelColumn<_PricingTableRow>> _buildColumns() => [
        AdminExcelColumn(
          key: 'idx',
          label: '#',
          defaultWidth: 52,
          minWidth: 44,
          align: TextAlign.center,
          cellBuilder: (_, __, i, p) => adminExcelText('${i + 1}', color: p.mutedColor, fontSize: 11.5, align: TextAlign.center),
        ),
        AdminExcelColumn(
          key: 'provider',
          label: 'Provider',
          defaultWidth: 118,
          minWidth: 86,
          comparator: (a, b) => a.providerCode.compareTo(b.providerCode),
          cellBuilder: (_, r, __, p) => adminExcelPill(
            _formatProvider(r.providerCode),
            r.providerCode == 'vtpass' ? p.blueMuted : (r.providerCode == 'clubkonnect' ? p.emerald : p.mutedColor),
          ),
        ),
        AdminExcelColumn(
          key: 'service',
          label: 'Service',
          defaultWidth: 100,
          minWidth: 78,
          comparator: (a, b) => a.serviceType.compareTo(b.serviceType),
          cellBuilder: (_, r, __, p) => adminExcelText(r.serviceType, color: p.titleColor),
        ),
        AdminExcelColumn(
          key: 'biller',
          label: 'Network / Biller',
          defaultWidth: 132,
          minWidth: 92,
          comparator: (a, b) => a.serviceId.compareTo(b.serviceId),
          cellBuilder: (_, r, __, p) => adminExcelText(_formatBiller(r.serviceId), color: p.mutedColor),
        ),
        AdminExcelColumn(
          key: 'name',
          label: 'Package Name',
          defaultWidth: 270,
          minWidth: 140,
          comparator: (a, b) => a.packageName.toLowerCase().compareTo(b.packageName.toLowerCase()),
          cellBuilder: (_, r, _, p) => adminExcelText(r.packageName, color: p.titleColor, weight: FontWeight.w500),
        ),
        AdminExcelColumn(
          key: 'value',
          label: 'Value / Qty',
          defaultWidth: 130,
          minWidth: 88,
          comparator: (a, b) => a.valueSort.compareTo(b.valueSort),
          cellBuilder: (_, r, _, p) => adminExcelPill(
            r.valueLabel,
            p.titleColor,
            bg: p.isDark ? const Color(0xFF232833) : const Color(0xFFEDF2F7),
          ),
        ),
        AdminExcelColumn(
          key: 'code',
          label: 'Code',
          defaultWidth: 148,
          minWidth: 88,
          comparator: (a, b) => a.packageCode.compareTo(b.packageCode),
          cellBuilder: (_, r, __, p) => adminExcelText(r.packageCode, color: p.mutedColor, monospace: true, fontSize: 11.5),
        ),
        AdminExcelColumn(
          key: 'base',
          label: 'Default Price',
          defaultWidth: 128,
          minWidth: 92,
          align: TextAlign.right,
          comparator: (a, b) => a.basePrice.compareTo(b.basePrice),
          cellBuilder: (_, r, __, p) => adminExcelText(
            r.isVariableAmount ? '${CurrencyFormatter.format(r.basePrice)}*' : CurrencyFormatter.format(r.basePrice),
            color: p.mutedColor,
            tabular: true,
            align: TextAlign.right,
          ),
        ),
        AdminExcelColumn(
          key: 'markup',
          label: 'Interest / Markup',
          defaultWidth: 152,
          minWidth: 106,
          comparator: (a, b) => a.markupAmount.compareTo(b.markupAmount),
          cellBuilder: (_, r, __, p) {
            final hasMarkup = r.appliedRule != null &&
                r.appliedRule!.markupType != 'none' &&
                r.appliedRule!.markupValue > 0;
            return Row(
              children: [
                Flexible(
                  child: adminExcelText(
                    r.markupLabel,
                    color: hasMarkup ? p.emerald : p.mutedColor,
                    weight: hasMarkup ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                if (r.ruleSourceHint.isNotEmpty) ...[
                  const SizedBox(width: 5),
                  Flexible(
                    child: adminExcelText(
                      '(${r.ruleSourceHint})',
                      color: p.mutedColor,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        AdminExcelColumn(
          key: 'final',
          label: 'Customer Pays',
          defaultWidth: 132,
          minWidth: 96,
          align: TextAlign.right,
          comparator: (a, b) => a.finalPrice.compareTo(b.finalPrice),
          cellBuilder: (_, r, __, p) => adminExcelText(
            r.isVariableAmount ? '${CurrencyFormatter.format(r.finalPrice)}*' : CurrencyFormatter.format(r.finalPrice),
            color: p.titleColor,
            weight: FontWeight.w700,
            tabular: true,
            align: TextAlign.right,
          ),
        ),
        AdminExcelColumn(
          key: 'cashback',
          label: 'Cashback',
          defaultWidth: 118,
          minWidth: 86,
          align: TextAlign.right,
          comparator: (a, b) => a.cashbackAmount.compareTo(b.cashbackAmount),
          cellBuilder: (_, r, __, p) => adminExcelText(
            r.cashbackAmount > 0
                ? (r.appliedRule?.cashbackType == 'percentage'
                    ? '+${CurrencyFormatter.format(r.cashbackAmount)} (${r.appliedRule!.cashbackAmount.toStringAsFixed(r.appliedRule!.cashbackAmount == r.appliedRule!.cashbackAmount.roundToDouble() ? 0 : 2)}%)'
                    : '+${CurrencyFormatter.format(r.cashbackAmount)}')
                : '₦0.00',
            color: r.cashbackAmount > 0 ? p.emerald : p.mutedColor,
            weight: r.cashbackAmount > 0 ? FontWeight.w600 : FontWeight.w400,
            tabular: true,
            align: TextAlign.right,
          ),
        ),
        AdminExcelColumn(
          key: 'status',
          label: 'Status',
          defaultWidth: 106,
          minWidth: 82,
          align: TextAlign.center,
          comparator: (a, b) => a.statusLabel.compareTo(b.statusLabel),
          cellBuilder: (_, r, __, p) {
            if (r.statusLabel == 'Custom') return adminExcelPill('Custom', p.emerald);
            if (r.statusLabel == 'Inherited') return adminExcelPill('Inherited', p.amberMuted);
            return adminExcelPill(
              'Default',
              p.mutedColor,
              bg: p.isDark ? const Color(0xFF212630) : const Color(0xFFF3F4F6),
            );
          },
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final wp = Provider.of<WalletProvider>(context);
    _initFromProvider(wp);

    final subProviderList = _subProviders[_selectedService] ?? ['*'];
    if (!subProviderList.contains(_selectedServiceId)) {
      _selectedServiceId = subProviderList.first;
    }

    final displayRows = _filteredRows();
    final ckCount = PackageCatalogService.countByProvider('clubkonnect');
    final vtpCount = PackageCatalogService.countByProvider('vtpass');
    final customCount = displayRows.where((r) => r.exactRule != null).length;
    final isBusy = PackageCatalogService.isSyncing ||
        PackageCatalogService.isLoadingFromDb ||
        _isLoadingRules;

    final notice = PackageCatalogService.lastServerNotice.value;

    return Container(
      color: p.bg,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Compact Top Filter & Sync Toolbar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.gridColor),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                adminFilterDropdown<String>(
                  label: 'Provider',
                  value: _selectedProvider,
                  width: 158,
                  p: p,
                  items: [
                    DropdownMenuItem(
                      value: '*',
                      child: Text('All Providers (${ckCount + vtpCount})', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'clubkonnect',
                      child: Text('ClubKonnect ($ckCount)', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'vtpass',
                      child: Text('VTPass ($vtpCount)', overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _selectedProvider = v);
                      _rebuildRows();
                    }
                  },
                ),
                adminFilterDropdown<String>(
                  label: 'Service',
                  value: _selectedService,
                  width: 132,
                  p: p,
                  items: _services.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _selectedService = v;
                        _selectedServiceId = (_subProviders[v] ?? ['*']).first;
                      });
                      _rebuildRows();
                    }
                  },
                ),
                adminFilterDropdown<String>(
                  label: 'Network / Biller',
                  value: _selectedServiceId,
                  width: 162,
                  p: p,
                  items: subProviderList
                      .map((id) => DropdownMenuItem(
                            value: id,
                            child: Text(id == '*' ? 'All Billers' : _formatBiller(id), overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _selectedServiceId = v);
                      _rebuildRows();
                    }
                  },
                ),
                adminTableSearchField(
                  controller: _searchController,
                  hint: 'Search name, code, or qty (e.g. 1 gig)...',
                  width: 275,
                  p: p,
                  onChanged: () => setState(() {}),
                ),
                FilterChip(
                  showCheckmark: false,
                  selected: _customRulesOnly,
                  onSelected: (v) => setState(() => _customRulesOnly = v),
                  label: const Text('Custom Only'),
                  backgroundColor: p.inputFill,
                  selectedColor: AppColors.primaryForest,
                  side: BorderSide(color: _customRulesOnly ? const Color(0xFF3B8C6C) : p.gridColor),
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _customRulesOnly ? Colors.white : p.titleColor,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                OutlinedButton.icon(
                  onPressed: () => _openFeesAndUnlockModal(wp),
                  icon: Icon(LucideIcons.percent, size: 14, color: p.mutedColor),
                  label: Text(
                    'Fees • P2P: ${wp.p2pTransferFeeSummary}',
                    style: TextStyle(fontSize: 12, color: p.titleColor),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: p.gridColor),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => AdminReferralSettingsDialog.show(context),
                  icon: Icon(LucideIcons.userPlus, size: 14, color: p.isDark ? AppColors.accentLime : AppColors.primaryForest),
                  label: Text(
                    'Referral Program',
                    style: TextStyle(fontSize: 12, color: p.titleColor, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: p.isDark ? AppColors.accentLime.withValues(alpha: 0.45) : AppColors.primaryForest.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _openNewDefaultRuleModal,
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: const Text('Default Rule', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: isBusy ? null : () => _triggerServerSync(),
                  icon: isBusy
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.refreshCw, size: 14),
                  label: Text(PackageCatalogService.isSyncing ? 'Syncing...' : 'Sync Both', style: const TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          Expanded(
            child: AdminExcelTable<_PricingTableRow>(
              columns: _buildColumns(),
              rows: displayRows,
              isLoading: isBusy && displayRows.isEmpty,
              loadingText: 'Syncing cached catalogs from ClubKonnect & VTPass...',
              emptyText: 'No packages found for this filter. Click "Sync Both" to pull live catalogs.',
              initialSortKey: 'name',
              initialSortAsc: true,
              onRowTap: _openRowEditModal,
              footerSummary:
                  '${displayRows.length} rows  •  $customCount custom rules  •  CK: $ckCount  •  VTP: $vtpCount${notice != null ? '  •  $notice' : '  •  Live watch active'}',
            ),
          ),
        ],
      ),
    );
  }

  Widget _kvMeta(String label, String value, Color mutedColor, Color valueColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: mutedColor)),
        const SizedBox(height: 1),
        Text(value, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: valueColor)),
      ],
    );
  }

  Widget _previewStat(String label, String value, Color mutedColor, Color valueColor, {bool bold = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: mutedColor)),
        const SizedBox(height: 2),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: valueColor),
        ),
      ],
    );
  }
}
