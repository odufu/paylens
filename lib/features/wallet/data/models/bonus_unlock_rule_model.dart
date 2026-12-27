class BonusUnlockRuleModel {
  final String id;
  final String title;
  final double bonusGranted;
  final String ruleType; // 'aggregation' | 'one_time'
  final String actionType; // 'funding' | 'airtime' | 'data' | 'electricity' | 'cable' | 'betting' | 'account_upgrade' | 'referral' | 'any_bill'
  final String? targetService; // optional explicit CTA route override ('data', 'electricity', 'kyc', etc.)
  final String category; // 'starter' | 'first_time' | 'growth' | 'referral' | 'custom'
  final int tierOrder;
  final double targetAmount;
  final double currentAmount;
  final double unlockAmount;
  final double unlockedActual;
  final String status; // 'active' | 'completed' | 'cancelled'
  final DateTime? completedAt;
  final DateTime? celebratedAt;
  final String? notes;

  const BonusUnlockRuleModel({
    required this.id,
    required this.title,
    required this.bonusGranted,
    required this.ruleType,
    required this.actionType,
    this.targetService,
    this.category = 'growth',
    this.tierOrder = 50,
    required this.targetAmount,
    required this.currentAmount,
    required this.unlockAmount,
    required this.unlockedActual,
    required this.status,
    this.completedAt,
    this.celebratedAt,
    this.notes,
  });

  static const List<String> categoryDisplayOrder = [
    'starter',
    'first_time',
    'growth',
    'referral',
    'custom',
  ];

  /// Extracts a clean first name for warm personalized messages.
  static String firstNameFrom(String? fullName, {String fallback = 'Friend'}) {
    final cleaned = (fullName ?? '').trim();
    if (cleaned.isEmpty ||
        cleaned.toLowerCase() == 'paylenze user' ||
        cleaned.toLowerCase() == 'user') {
      return fallback;
    }
    return cleaned.split(RegExp(r'\s+')).first;
  }

  bool get isCompleted => status == 'completed';
  bool get needsCelebration => isCompleted && celebratedAt == null;
  double get progress =>
      targetAmount <= 0 ? 1.0 : (currentAmount / targetAmount).clamp(0.0, 1.0);

  /// Target service key for navigating users directly to complete this bonus term.
  String get resolvedTargetService {
    final explicit = (targetService ?? '').trim().toLowerCase();
    if (explicit.isNotEmpty) return explicit;
    switch (actionType.toLowerCase()) {
      case 'funding':
        return 'fund_wallet';
      case 'airtime':
        return 'airtime';
      case 'data':
        return 'data';
      case 'electricity':
        return 'electricity';
      case 'cable':
        return 'cable';
      case 'betting':
        return 'betting';
      case 'account_upgrade':
        return 'kyc';
      case 'referral':
        return 'referral';
      default:
        return 'data';
    }
  }

  /// Localized CTA label directing the user to fulfill this term.
  String localizedCtaLabel(String Function(String, [Map<String, String>?]) tr) {
    switch (resolvedTargetService) {
      case 'fund_wallet':
        return tr('bonus_cta_fund_wallet');
      case 'airtime':
        return tr('bonus_cta_airtime');
      case 'data':
        return tr('bonus_cta_data');
      case 'electricity':
        return tr('bonus_cta_electricity');
      case 'cable':
        return tr('bonus_cta_cable');
      case 'betting':
        return tr('bonus_cta_betting');
      case 'waec':
        return tr('bonus_cta_waec');
      case 'jamb':
        return tr('bonus_cta_jamb');
      case 'budget':
        return tr('bonus_cta_budget');
      case 'bulk_sub':
        return tr('bonus_cta_bulk_sub');
      case 'transfer':
        return tr('bonus_cta_transfer');
      case 'kyc':
        return tr('bonus_cta_kyc');
      case 'referral':
        return tr('bonus_cta_referral');
      case 'profile':
        return tr('bonus_cta_profile');
      default:
        return tr('bonus_cta_data');
    }
  }

  String get typeLabel => ruleType == 'one_time' ? 'One-Time Task' : 'Cumulative Goal';

  String localizedTypeLabel(String Function(String, [Map<String, String>?]) tr) =>
      ruleType == 'one_time' ? tr('bonus_type_one_time') : tr('bonus_type_cumulative');

  String localizedCategoryLabel(String Function(String, [Map<String, String>?]) tr) {
    switch (category) {
      case 'starter':
        return tr('bonus_cat_starter');
      case 'first_time':
        return tr('bonus_cat_first_time');
      case 'referral':
        return tr('bonus_cat_referral');
      case 'custom':
        return tr('bonus_cat_custom');
      default:
        return tr('bonus_cat_growth');
    }
  }

  String localizedCategorySubtitle(String Function(String, [Map<String, String>?]) tr) {
    switch (category) {
      case 'starter':
        return tr('bonus_cat_starter_sub');
      case 'first_time':
        return tr('bonus_cat_first_time_sub');
      case 'referral':
        return tr('bonus_cat_referral_sub');
      case 'custom':
        return tr('bonus_cat_custom_sub');
      default:
        return tr('bonus_cat_growth_sub');
    }
  }

  /// Short direct instruction headline displayed on each bonus term card (English fallback).
  String instructionalTitle(String Function(double) fmt) {
    final unlockStr = fmt(isCompleted && unlockedActual > 0 ? unlockedActual : unlockAmount)
        .replaceAll('.00', '');
    final tgtStr = fmt(targetAmount).replaceAll('.00', '');
    final scope = ruleType == 'one_time' ? ' (one-time)' : '';
    switch (actionType) {
      case 'funding':
        return 'Fund wallet worth $tgtStr$scope to unlock $unlockStr';
      case 'airtime':
        return 'Buy airtime worth $tgtStr$scope to unlock $unlockStr';
      case 'data':
        return 'Buy data worth $tgtStr$scope to unlock $unlockStr';
      case 'electricity':
        return 'Pay electricity bill worth $tgtStr$scope to unlock $unlockStr';
      case 'cable':
        return 'Pay Cable TV worth $tgtStr$scope to unlock $unlockStr';
      case 'betting':
        return 'Fund betting wallet worth $tgtStr$scope to unlock $unlockStr';
      case 'account_upgrade':
        return 'Upgrade account (Tier 2 KYC) to unlock $unlockStr';
      case 'referral':
        final n = targetAmount.round().clamp(1, 999);
        return 'Refer $n friend${n == 1 ? '' : 's'} to unlock $unlockStr';
      default:
        return 'Pay any utility bill (excl. betting) worth $tgtStr$scope to unlock $unlockStr';
    }
  }

  /// Localized direct instruction headline in en/ha/ig/yo.
  String localizedInstructionalTitle(
    String Function(double) fmt,
    String Function(String, [Map<String, String>?]) tr,
  ) {
    final unlockStr = fmt(isCompleted && unlockedActual > 0 ? unlockedActual : unlockAmount)
        .replaceAll('.00', '');
    final tgtStr = fmt(targetAmount).replaceAll('.00', '');
    final scope = ruleType == 'one_time' ? tr('bonus_scope_one_time') : '';
    final params = {'tgt': tgtStr, 'scope': scope, 'unlock': unlockStr};
    switch (actionType) {
      case 'funding':
        return tr('bonus_inst_funding', params);
      case 'airtime':
        return tr('bonus_inst_airtime', params);
      case 'data':
        return tr('bonus_inst_data', params);
      case 'electricity':
        return tr('bonus_inst_electricity', params);
      case 'cable':
        return tr('bonus_inst_cable', params);
      case 'betting':
        return tr('bonus_inst_betting', params);
      case 'account_upgrade':
        return tr('bonus_inst_upgrade', {'unlock': unlockStr});
      case 'referral':
        final n = targetAmount.round().clamp(1, 999);
        return n == 1
            ? tr('bonus_inst_referral_one', {'unlock': unlockStr})
            : tr('bonus_inst_referral_many', {'n': '$n', 'unlock': unlockStr});
      default:
        return tr('bonus_inst_any_bill', params);
    }
  }

  String get actionLabel {
    switch (actionType) {
      case 'funding':
        return 'Wallet Funding';
      case 'airtime':
        return 'Airtime';
      case 'data':
        return 'Data Bundles';
      case 'electricity':
        return 'Electricity';
      case 'cable':
        return 'Cable TV';
      case 'betting':
        return 'Betting Funding';
      case 'account_upgrade':
        return 'Tier 2 KYC Upgrade';
      case 'referral':
        return 'Referral Bonus';
      default:
        return 'Any Utility Bill (excl. betting)';
    }
  }

  String localizedActionLabel(String Function(String, [Map<String, String>?]) tr) {
    switch (actionType) {
      case 'funding':
        return tr('bonus_action_funding');
      case 'airtime':
        return tr('bonus_action_airtime');
      case 'data':
        return tr('bonus_action_data');
      case 'electricity':
        return tr('bonus_action_electricity');
      case 'cable':
        return tr('bonus_action_cable');
      case 'betting':
        return tr('bonus_action_betting');
      case 'account_upgrade':
        return tr('bonus_action_upgrade');
      case 'referral':
        return tr('bonus_action_referral');
      default:
        return tr('bonus_action_any_bill');
    }
  }

  /// Localized plain-language instruction shown when a user taps a bonus term.
  String localizedExplainHowToUnlock(
    String Function(double) fmt,
    String Function(String, [Map<String, String>?]) tr,
  ) {
    final unlockStr = fmt(isCompleted && unlockedActual > 0 ? unlockedActual : unlockAmount);
    if (isCompleted) {
      return tr('bonus_exp_done', {'unlock': unlockStr});
    }
    if (actionType == 'account_upgrade') {
      return tr('bonus_exp_upgrade', {'unlock': unlockStr});
    }
    if (actionType == 'referral') {
      final n = targetAmount.round().clamp(1, 999);
      final done = currentAmount.round();
      final rem = (n - done).clamp(0, n);
      return rem == 1
          ? tr('bonus_exp_referral_one', {'unlock': unlockStr})
          : tr('bonus_exp_referral_many', {'n': '$rem', 'unlock': unlockStr});
    }
    final remaining = (targetAmount - currentAmount).clamp(0.0, targetAmount);
    final remStr = fmt(remaining);
    final tgtStr = fmt(targetAmount);
    final params = {'tgt': tgtStr, 'rem': remStr, 'unlock': unlockStr};
    if (ruleType == 'one_time') {
      switch (actionType) {
        case 'funding':
          return tr('bonus_exp_ot_funding', params);
        case 'airtime':
          return tr('bonus_exp_ot_airtime', params);
        case 'data':
          return tr('bonus_exp_ot_data', params);
        case 'electricity':
          return tr('bonus_exp_ot_electricity', params);
        case 'cable':
          return tr('bonus_exp_ot_cable', params);
        case 'betting':
          return tr('bonus_exp_ot_betting', params);
        default:
          return tr('bonus_exp_ot_any_bill', params);
      }
    }
    switch (actionType) {
      case 'funding':
        return tr('bonus_exp_agg_funding', params);
      case 'airtime':
        return tr('bonus_exp_agg_airtime', params);
      case 'data':
        return tr('bonus_exp_agg_data', params);
      case 'electricity':
        return tr('bonus_exp_agg_electricity', params);
      case 'cable':
        return tr('bonus_exp_agg_cable', params);
      case 'betting':
        return tr('bonus_exp_agg_betting', params);
      default:
        return tr('bonus_exp_agg_any_bill', params);
    }
  }

  /// English fallback explanation for non-localized admin contexts.
  String explainHowToUnlock(String Function(double) fmt) {
    final unlockStr = fmt(isCompleted && unlockedActual > 0 ? unlockedActual : unlockAmount);
    if (isCompleted) {
      return 'Task complete! $unlockStr has been unlocked straight into your Cashback Balance.';
    }
    if (actionType == 'account_upgrade') {
      return 'Go to Profile → Account Verification and verify your BVN to upgrade to Tier 2. As soon as your upgrade is approved, $unlockStr unlocks into your Cashback Balance.';
    }
    if (actionType == 'referral') {
      final n = targetAmount.round().clamp(1, 999);
      final done = currentAmount.round();
      final rem = (n - done).clamp(0, n);
      return 'Share your PayLenze referral code with friends. Once $rem more referred friend${rem == 1 ? '' : 's'} sign up and make their first qualifying wallet funding, $unlockStr unlocks into your Cashback Balance — plus you earn 0.1% on their first 100 fundings!';
    }
    final remaining = (targetAmount - currentAmount).clamp(0.0, targetAmount);
    final remStr = fmt(remaining);
    final tgtStr = fmt(targetAmount);
    if (ruleType == 'one_time') {
      return 'Complete a single $actionLabel order of $tgtStr or more to unlock $unlockStr into your Cashback Balance.';
    }
    return 'Complete $actionLabel orders totaling $tgtStr ($remStr remaining) to unlock $unlockStr into your Cashback Balance.';
  }

  factory BonusUnlockRuleModel.fromJson(Map<String, dynamic> json) =>
      BonusUnlockRuleModel(
        id: json['id'].toString(),
        title: (json['title'] ?? 'Bonus Unlock Rule').toString(),
        bonusGranted: (json['bonus_granted'] as num?)?.toDouble() ?? 0.0,
        ruleType: (json['rule_type'] ?? 'aggregation').toString(),
        actionType: (json['action_type'] ?? 'funding').toString(),
        targetService: json['target_service']?.toString(),
        category: (json['category'] ?? 'growth').toString(),
        tierOrder: (json['tier_order'] as num?)?.toInt() ?? 50,
        targetAmount: (json['target_amount'] as num?)?.toDouble() ?? 0.0,
        currentAmount: (json['current_amount'] as num?)?.toDouble() ?? 0.0,
        unlockAmount: (json['unlock_amount'] as num?)?.toDouble() ?? 0.0,
        unlockedActual: (json['unlocked_actual'] as num?)?.toDouble() ?? 0.0,
        status: (json['status'] ?? 'active').toString(),
        completedAt: json['completed_at'] != null
            ? DateTime.tryParse(json['completed_at'].toString())
            : null,
        celebratedAt: json['celebrated_at'] != null
            ? DateTime.tryParse(json['celebrated_at'].toString())
            : null,
        notes: json['notes']?.toString(),
      );
}
