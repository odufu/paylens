import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/core/services/supabase_service.dart';

class PackagePricingRule {
  final String id;
  final String providerCode; // 'clubkonnect', 'vtpass', or '*'
  final String serviceType;  // 'Airtime', 'Data', 'Electricity', 'Cable TV', 'Betting', 'Smile', 'WAEC', 'JAMB'
  final String serviceId;    // 'mtn', 'airtel', 'dstv', 'abuja-electric', or '*'
  final String packageCode;  // variation_code or '*'
  final String packageName;
  final String markupType;   // 'none', 'percentage', 'fixed'
  final double markupValue;
  final String cashbackType; // 'fixed', 'percentage'
  final double cashbackAmount;
  final bool isActive;

  const PackagePricingRule({
    required this.id,
    required this.providerCode,
    required this.serviceType,
    required this.serviceId,
    required this.packageCode,
    this.packageName = '',
    this.markupType = 'none',
    this.markupValue = 0.0,
    this.cashbackType = 'fixed',
    this.cashbackAmount = 0.0,
    this.isActive = true,
  });

  factory PackagePricingRule.fromJson(Map<String, dynamic> json) => PackagePricingRule(
        id: json['id'].toString(),
        providerCode: (json['provider_code'] ?? '*').toString().toLowerCase(),
        serviceType: (json['service_type'] ?? '').toString(),
        serviceId: (json['service_id'] ?? '*').toString().toLowerCase(),
        packageCode: (json['package_code'] ?? '*').toString(),
        packageName: (json['package_name'] ?? '').toString(),
        markupType: (json['markup_type'] ?? 'none').toString(),
        markupValue: (json['markup_value'] as num?)?.toDouble() ?? 0.0,
        cashbackType: (json['cashback_type'] ?? 'fixed').toString().toLowerCase() == 'percentage'
            ? 'percentage'
            : 'fixed',
        cashbackAmount: (json['cashback_amount'] as num?)?.toDouble() ?? 0.0,
        isActive: json['is_active'] as bool? ?? true,
      );

  double computeMarkup(double basePrice) {
    if (!isActive || markupValue <= 0) return 0.0;
    if (markupType == 'percentage') {
      return double.parse((basePrice * markupValue / 100.0).toStringAsFixed(2));
    }
    if (markupType == 'fixed') {
      return double.parse(markupValue.toStringAsFixed(2));
    }
    return 0.0;
  }

  double computeCashback(double basePrice) {
    if (!isActive || cashbackAmount <= 0) return 0.0;
    if (cashbackType == 'percentage') {
      return double.parse((basePrice * cashbackAmount / 100.0).toStringAsFixed(2));
    }
    return double.parse(cashbackAmount.toStringAsFixed(2));
  }

  String get cashbackLabel {
    if (cashbackAmount <= 0) return '₦0.00';
    if (cashbackType == 'percentage') {
      return '+${cashbackAmount.toStringAsFixed(cashbackAmount == cashbackAmount.roundToDouble() ? 0 : 2)}%';
    }
    return '+₦${cashbackAmount.toStringAsFixed(cashbackAmount == cashbackAmount.roundToDouble() ? 0 : 2)}';
  }

  String get markupLabel {
    if (markupType == 'percentage' && markupValue > 0) {
      return '+${markupValue.toStringAsFixed(markupValue == markupValue.roundToDouble() ? 0 : 2)}%';
    }
    if (markupType == 'fixed' && markupValue > 0) {
      return '+₦${markupValue.toStringAsFixed(markupValue == markupValue.roundToDouble() ? 0 : 2)}';
    }
    return 'No markup';
  }
}

class ResolvedPackagePrice {
  final double basePrice;
  final double markupAmount;
  final double finalPrice;
  final double cashbackAmount;
  final PackagePricingRule? appliedRule;

  const ResolvedPackagePrice({
    required this.basePrice,
    required this.markupAmount,
    required this.finalPrice,
    required this.cashbackAmount,
    this.appliedRule,
  });
}

/// Centralized real-time package markup & outright cashback engine.
/// By default (no matching rule), users pay the provider's exact original price with ₦0 cashback.
class PricingService {
  static List<PackagePricingRule> _rules = [];
  static StreamSubscription? _realtimeSub;
  static bool _isLoaded = false;

  static List<PackagePricingRule> get rules => List.unmodifiable(_rules);

  static Future<void> init() async {
    await refresh();
    _subscribeRealtime();
  }

  static Future<void> refresh() async {
    try {
      final res = await SupabaseService.client
          .from('package_pricing_rules')
          .select()
          .order('service_type')
          .order('updated_at', ascending: false);

      _rules = List<Map<String, dynamic>>.from(res as List)
          .map(PackagePricingRule.fromJson)
          .toList();
      _isLoaded = true;
    } catch (e) {
      debugPrint('PricingService refresh error: $e');
    }
  }

  static void _subscribeRealtime() {
    try {
      _realtimeSub?.cancel();
      _realtimeSub = SupabaseService.client
          .from('package_pricing_rules')
          .stream(primaryKey: ['id'])
          .listen((data) {
            _rules = data.map(PackagePricingRule.fromJson).toList();
            _isLoaded = true;
          });
    } catch (e) {
      debugPrint('PricingService realtime error: $e');
    }
  }

  static PackagePricingRule? findBestRule({
    String? providerCode,
    required String serviceType,
    String serviceId = '*',
    String packageCode = '*',
  }) {
    if (!_isLoaded) {
      init();
    }
    final activeGateway = (providerCode ?? ProviderRouterService.activeVendingGateway).toLowerCase();
    final svcTypeLower = serviceType.trim().toLowerCase();
    final svcIdLower = serviceId.trim().isEmpty ? '*' : serviceId.trim().toLowerCase();
    final pkgTrim = packageCode.trim().isEmpty ? '*' : packageCode.trim();

    PackagePricingRule? best;
    int bestScore = -1;

    for (final rule in _rules) {
      if (!rule.isActive) continue;
      if (rule.serviceType.toLowerCase() != svcTypeLower) continue;
      if (rule.providerCode != '*' && rule.providerCode != activeGateway) continue;
      if (rule.serviceId != '*' && rule.serviceId != svcIdLower) continue;
      if (rule.packageCode != '*' && rule.packageCode != pkgTrim) continue;

      final score = (rule.providerCode == activeGateway ? 4 : 0) +
          (rule.serviceId == svcIdLower && rule.serviceId != '*' ? 2 : 0) +
          (rule.packageCode == pkgTrim && rule.packageCode != '*' ? 1 : 0);

      if (score > bestScore) {
        bestScore = score;
        best = rule;
      }
    }
    return best;
  }

  static ResolvedPackagePrice resolve({
    required double basePrice,
    required String serviceType,
    String serviceId = '*',
    String packageCode = '*',
    String? providerCode,
  }) {
    final rule = findBestRule(
      providerCode: providerCode,
      serviceType: serviceType,
      serviceId: serviceId,
      packageCode: packageCode,
    );
    final markup = rule?.computeMarkup(basePrice) ?? 0.0;
    final cashback = rule?.computeCashback(basePrice) ?? 0.0;
    final finalPrice = double.parse((basePrice + markup).toStringAsFixed(2));
    return ResolvedPackagePrice(
      basePrice: basePrice,
      markupAmount: markup,
      finalPrice: finalPrice,
      cashbackAmount: cashback,
      appliedRule: rule,
    );
  }

  static void dispose() {
    _realtimeSub?.cancel();
  }
}
