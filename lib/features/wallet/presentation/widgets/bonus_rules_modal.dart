import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/core/utils/app_action_router.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/wallet/data/models/bonus_unlock_rule_model.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'bonus_guide_sheet.dart';

class BonusRulesModal extends StatefulWidget {
  final double bonusBalance;
  final double cashbackBalance;
  final List<BonusUnlockRuleModel> rules;
  final bool isBalanceVisible;
  final Future<void> Function()? onRefresh;

  const BonusRulesModal({
    super.key,
    required this.bonusBalance,
    required this.cashbackBalance,
    required this.rules,
    required this.isBalanceVisible,
    this.onRefresh,
  });

  static Future<void> show(
    BuildContext context, {
    required double bonusBalance,
    required double cashbackBalance,
    required List<BonusUnlockRuleModel> rules,
    required bool isBalanceVisible,
    Future<void> Function()? onRefresh,
  }) {
    HapticFeedback.lightImpact();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BonusRulesModal(
        bonusBalance: bonusBalance,
        cashbackBalance: cashbackBalance,
        rules: rules,
        isBalanceVisible: isBalanceVisible,
        onRefresh: onRefresh,
      ),
    );
  }

  @override
  State<BonusRulesModal> createState() => _BonusRulesModalState();
}

class _BonusRulesModalState extends State<BonusRulesModal> {
  String? _expandedRuleId;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRules());
  }

  Future<void> _refreshRules() async {
    if (!mounted) return;
    setState(() => _isRefreshing = true);
    try {
      await context.read<WalletProvider>().fetchBonusRules();
    } catch (_) {}
    if (mounted) setState(() => _isRefreshing = false);
  }

  Future<void> _handleRuleCta(BuildContext context, BonusUnlockRuleModel rule) async {
    final target = rule.resolvedTargetService;
    final nav = Navigator.of(context);
    final rootCtx = nav.context;
    HapticFeedback.lightImpact();
    nav.pop();
    if (target == 'referral') {
      if (rootCtx.mounted) {
        await BonusGuideSheet.show(rootCtx);
      }
      return;
    }
    await AppActionRouter.navigate(rootCtx, actionType: target);
  }

  IconData _iconForAction(String action) {
    switch (action.toLowerCase()) {
      case 'funding':
        return LucideIcons.wallet;
      case 'airtime':
        return LucideIcons.phoneCall;
      case 'data':
        return LucideIcons.wifi;
      case 'electricity':
        return LucideIcons.zap;
      case 'cable':
        return LucideIcons.tv;
      case 'betting':
        return LucideIcons.trophy;
      case 'account_upgrade':
        return LucideIcons.shieldCheck;
      case 'referral':
        return LucideIcons.userPlus;
      default:
        return LucideIcons.receipt;
    }
  }

  IconData _iconForCategory(String category) {
    switch (category) {
      case 'starter':
        return LucideIcons.rocket;
      case 'first_time':
        return LucideIcons.sparkles;
      case 'referral':
        return LucideIcons.userPlus;
      case 'custom':
        return LucideIcons.star;
      default:
        return LucideIcons.trendingUp;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141817) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1B2220) : const Color(0xFFF3F7F5);
    final border = isDark ? const Color(0xFF283530) : const Color(0xFFDCE6E1);
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    final mutedColor = isDark ? Colors.white60 : AppColors.textGrey;
    final tr = context.tr;
    final firstName = BonusUnlockRuleModel.firstNameFrom(
      context.watch<AuthProvider>().userFullName,
    );

    return Consumer<WalletProvider>(
      builder: (context, wp, _) {
        final liveBonus = wp.bonusBalance;
        final liveCashback = wp.cashbackBalance;
        final liveRules = wp.bonusRules
            .where((r) => r.status != 'cancelled')
            .toList()
          ..sort((a, b) {
            final t = a.tierOrder.compareTo(b.tierOrder);
            return t != 0 ? t : a.targetAmount.compareTo(b.targetAmount);
          });
        final completedCount = liveRules.where((r) => r.isCompleted).length;
        final visible = wp.isBalanceVisible;

        // Group rules cleanly into Quick Start -> First-Time -> Growth -> Referral -> Custom
        final Map<String, List<BonusUnlockRuleModel>> grouped = {};
        for (final cat in BonusUnlockRuleModel.categoryDisplayOrder) {
          final items = liveRules.where((r) => r.category == cat).toList();
          if (items.isNotEmpty) {
            grouped[cat] = items;
          }
        }
        final otherItems = liveRules
            .where((r) => !BonusUnlockRuleModel.categoryDisplayOrder.contains(r.category))
            .toList();
        if (otherItems.isNotEmpty) {
          grouped.putIfAbsent('growth', () => []).addAll(otherItems);
        }

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.87,
          ),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.primaryForest, Color(0xFF0B6E4A)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.accentLime.withValues(alpha: 0.45),
                        ),
                      ),
                      child: const Icon(LucideIcons.gift, color: AppColors.accentLime, size: 21),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('bonus_modal_title'),
                            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: titleColor),
                          ),
                          Text(
                            tr('bonus_modal_sub_named', {'name': firstName}),
                            style: TextStyle(fontSize: 11.5, color: mutedColor),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        Navigator.pop(context);
                        BonusGuideSheet.show(context);
                      },
                      tooltip: tr('bonus_invite_tooltip'),
                      icon: Icon(
                        LucideIcons.userPlus,
                        size: 17,
                        color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                      ),
                    ),
                    IconButton(
                      onPressed: _isRefreshing ? null : _refreshRules,
                      tooltip: tr('bonus_refresh_tooltip'),
                      icon: _isRefreshing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accentLime),
                            )
                          : Icon(LucideIcons.refreshCw, size: 17, color: mutedColor),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(LucideIcons.x, size: 19, color: mutedColor),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.primaryForest, Color(0xFF0A3D2C)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('bonus_locked_label'),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              visible ? CurrencyFormatter.format(liveBonus) : '₦ ••••',
                              style: const TextStyle(
                                color: AppColors.accentLime,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.accentLime.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              tr('bonus_done_ratio', {
                                'done': '$completedCount',
                                'total': '${liveRules.length}',
                              }),
                              style: const TextStyle(color: AppColors.accentLime, fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              tr('bonus_cb_short', {
                                'amt': visible ? CurrencyFormatter.format(liveCashback) : '•••',
                              }),
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: liveRules.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.sparkles, size: 36, color: mutedColor),
                            const SizedBox(height: 10),
                            Text(
                              _isRefreshing ? tr('bonus_loading_tasks') : tr('bonus_no_tasks_title'),
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: titleColor),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tr('bonus_no_tasks_sub'),
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: mutedColor, height: 1.4),
                            ),
                          ],
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
                        shrinkWrap: true,
                        children: [
                          for (final entry in grouped.entries) ...[
                            _buildCategoryHeader(
                              category: entry.key,
                              items: entry.value,
                              isDark: isDark,
                              titleColor: titleColor,
                              mutedColor: mutedColor,
                              tr: tr,
                            ),
                            const SizedBox(height: 8),
                            for (final rule in entry.value) ...[
                              _buildRuleCard(
                                rule: rule,
                                isDark: isDark,
                                cardBg: cardBg,
                                border: border,
                                titleColor: titleColor,
                                mutedColor: mutedColor,
                                tr: tr,
                              ),
                              const SizedBox(height: 9),
                            ],
                            const SizedBox(height: 8),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCategoryHeader({
    required String category,
    required List<BonusUnlockRuleModel> items,
    required bool isDark,
    required Color titleColor,
    required Color mutedColor,
    required String Function(String, [Map<String, String>?]) tr,
  }) {
    final sample = items.first;
    final doneCount = items.where((r) => r.isCompleted).length;
    final accent = isDark ? AppColors.accentLime : AppColors.primaryForest;

    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: AppColors.primaryForest.withValues(alpha: isDark ? 0.5 : 0.10),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(_iconForCategory(category), size: 15, color: accent),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sample.localizedCategoryLabel(tr),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                  color: titleColor,
                ),
              ),
              Text(
                sample.localizedCategorySubtitle(tr),
                style: TextStyle(fontSize: 10.5, color: mutedColor),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: doneCount == items.length
                ? AppColors.successGreen.withValues(alpha: 0.16)
                : AppColors.primaryForest.withValues(alpha: isDark ? 0.45 : 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$doneCount/${items.length}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: doneCount == items.length ? AppColors.successGreen : accent,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRuleCard({
    required BonusUnlockRuleModel rule,
    required bool isDark,
    required Color cardBg,
    required Color border,
    required Color titleColor,
    required Color mutedColor,
    required String Function(String, [Map<String, String>?]) tr,
  }) {
    final done = rule.isCompleted;
    final pct = rule.progress;
    final isExpanded = _expandedRuleId == rule.id;
    final ctaLabel = rule.localizedCtaLabel(tr);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _expandedRuleId = isExpanded ? null : rule.id;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: done
                ? AppColors.successGreen.withValues(alpha: 0.55)
                : (isExpanded
                    ? (isDark
                        ? AppColors.accentLime.withValues(alpha: 0.6)
                        : AppColors.primaryForest.withValues(alpha: 0.55))
                    : border),
            width: (done || isExpanded) ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: done
                        ? AppColors.successGreen.withValues(alpha: 0.16)
                        : AppColors.primaryForest.withValues(alpha: isDark ? 0.45 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    done ? LucideIcons.checkCircle2 : _iconForAction(rule.actionType),
                    color: done
                        ? AppColors.successGreen
                        : (isDark ? AppColors.accentLime : AppColors.primaryForest),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              rule.localizedInstructionalTitle(CurrencyFormatter.format, tr),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.6,
                                color: titleColor,
                                height: 1.25,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            isExpanded ? LucideIcons.chevronUp : LucideIcons.info,
                            size: 13.5,
                            color: isDark
                                ? AppColors.accentLime.withValues(alpha: 0.85)
                                : AppColors.primaryForest.withValues(alpha: 0.75),
                          ),
                        ],
                      ),
                      Text(
                        '${rule.localizedTypeLabel(tr)} • ${rule.localizedActionLabel(tr)}',
                        style: TextStyle(fontSize: 10.5, color: mutedColor),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: done
                        ? AppColors.successGreen.withValues(alpha: 0.16)
                        : AppColors.primaryForest.withValues(alpha: isDark ? 0.55 : 0.10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (done) ...[
                        const Icon(LucideIcons.check, size: 12, color: AppColors.successGreen),
                        const SizedBox(width: 3),
                      ],
                      Text(
                        done
                            ? tr('bonus_unlocked_pill', {
                                'amt': CurrencyFormatter.format(
                                  rule.unlockedActual > 0 ? rule.unlockedActual : rule.unlockAmount,
                                ).replaceAll('.00', ''),
                              })
                            : tr('bonus_unlock_pill', {
                                'amt': CurrencyFormatter.format(rule.unlockAmount).replaceAll('.00', ''),
                              }),
                        style: TextStyle(
                          fontSize: 10.2,
                          fontWeight: FontWeight.w800,
                          color: done
                              ? AppColors.successGreen
                              : (isDark ? AppColors.accentLime : AppColors.primaryForest),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            PulsingProgressBar(
              progress: done ? 1.0 : pct,
              completed: done,
              height: 8,
              isDark: isDark,
              trackColor: isDark ? Colors.white10 : const Color(0xFFD6E2DC),
              completedColor: AppColors.successGreen,
              pulseTrackWhenEmpty: true,
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    done
                        ? tr('bonus_completed_sent')
                        : rule.actionType == 'account_upgrade'
                            ? tr('bonus_verify_bvn_short')
                            : rule.actionType == 'referral'
                                ? tr('bonus_referral_progress', {
                                    'cur': '${rule.currentAmount.round()}',
                                    'tgt': '${rule.targetAmount.round()}',
                                  })
                                : '${CurrencyFormatter.format(rule.currentAmount)} / ${CurrencyFormatter.format(rule.targetAmount)}',
                    style: TextStyle(
                      fontSize: 10.8,
                      fontWeight: done ? FontWeight.w700 : FontWeight.w500,
                      color: done ? AppColors.successGreen : mutedColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${(done ? 100 : (pct * 100)).round()}%',
                  style: TextStyle(
                    fontSize: 10.8,
                    fontWeight: FontWeight.w800,
                    color: done ? AppColors.successGreen : titleColor,
                  ),
                ),
              ],
            ),
            if (!done && !isExpanded) ...[
              const SizedBox(height: 9),
              Align(
                alignment: Alignment.centerRight,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _handleRuleCta(context, rule),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ctaLabel,
                          style: TextStyle(
                            fontSize: 10.8,
                            fontWeight: FontWeight.w800,
                            color: isDark ? const Color(0xFF042619) : AppColors.accentLime,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          LucideIcons.arrowRight,
                          size: 12.5,
                          color: isDark ? const Color(0xFF042619) : AppColors.accentLime,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: isExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              firstChild: const SizedBox.shrink(),
              secondChild: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.primaryForest.withValues(alpha: 0.35)
                      : AppColors.primaryForest.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark
                        ? AppColors.accentLime.withValues(alpha: 0.30)
                        : AppColors.primaryForest.withValues(alpha: 0.22),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          LucideIcons.lightbulb,
                          size: 15,
                          color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            rule.localizedExplainHowToUnlock(CurrencyFormatter.format, tr),
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.92)
                                  : AppColors.textDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!done) ...[
                      const SizedBox(height: 10),
                      ElevatedButton.icon(
                        onPressed: () => _handleRuleCta(context, rule),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isDark ? AppColors.accentLime : AppColors.primaryForest,
                          foregroundColor: isDark ? const Color(0xFF042619) : AppColors.accentLime,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          minimumSize: const Size(double.infinity, 40),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 0,
                        ),
                        icon: Icon(_iconForAction(rule.actionType), size: 15),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                ctaLabel,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Icon(LucideIcons.arrowRight, size: 14),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
