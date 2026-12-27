import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/wallet/data/models/bonus_unlock_rule_model.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'bonus_rules_modal.dart';

/// Personalized, localized floating sheet explaining how to earn & unlock bonuses
/// (including the user's shareable referral link for WhatsApp, X, Facebook, Telegram, and native share).
class BonusGuideSheet extends StatelessWidget {
  const BonusGuideSheet({super.key});

  static Future<void> show(BuildContext context) {
    HapticFeedback.lightImpact();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BonusGuideSheet(),
    );
  }

  static OverlayEntry? _activeBannerOverlay;

  /// Displays a sleek, personalized, localized top-mounted floating notification card
  /// with a badge, brief confetti burst, ~8.5s stay, and smooth slide/fade exit.
  static void showQuietBanner(
    BuildContext context,
    WalletProvider wp, {
    String? customerName,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _activeBannerOverlay?.remove();
    _activeBannerOverlay = null;

    String? resolvedName = customerName;
    if (resolvedName == null || resolvedName.trim().isEmpty) {
      try {
        resolvedName = Provider.of<AuthProvider>(context, listen: false).userFullName;
      } catch (_) {}
    }
    final firstName = BonusUnlockRuleModel.firstNameFrom(resolvedName);
    final tr = context.trRead;

    final bonusFmt = CurrencyFormatter.format(wp.referralBonusAmount).replaceAll('.00', '');
    final pctStr = wp.referralFundingPct.toString();
    final hasLocked = wp.bonusBalance > 0;
    final lockedFmt = CurrencyFormatter.format(wp.bonusBalance).replaceAll('.00', '');

    final title = hasLocked
        ? tr('bonus_toast_title_vault', {'name': firstName})
        : tr('bonus_toast_title_invite', {'name': firstName});
    final subtitle = hasLocked
        ? tr('bonus_toast_sub_vault', {'bonus': bonusFmt, 'pct': pctStr, 'locked': lockedFmt})
        : tr('bonus_toast_sub_invite', {'bonus': bonusFmt, 'pct': pctStr, 'max': '${wp.referralMaxFundings}'});

    late OverlayEntry entry;
    void removeEntry() {
      if (identical(_activeBannerOverlay, entry)) {
        entry.remove();
        _activeBannerOverlay = null;
      }
    }

    entry = OverlayEntry(
      builder: (_) => _TopBonusToastOverlay(
        title: title,
        subtitle: subtitle,
        ctaLabel: tr('bonus_toast_view'),
        onTap: () {
          removeEntry();
          if (context.mounted) BonusGuideSheet.show(context);
        },
        onDismiss: removeEntry,
      ),
    );
    _activeBannerOverlay = entry;
    overlay.insert(entry);
  }

  Future<void> _openExternalUrl(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.trRead('bonus_share_err'))),
      );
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
        final code = wp.referralCode.isNotEmpty ? wp.referralCode : tr('bonus_pending_code');
        final link = wp.referralLink.isNotEmpty
            ? wp.referralLink
            : 'https://paylenze.com';
        final hasCode = wp.referralCode.isNotEmpty;
        final bonusStr = CurrencyFormatter.format(wp.referralBonusAmount).replaceAll('.00', '');
        final pctStr = wp.referralFundingPct.toString();
        final activeRules = wp.bonusRules
            .where((r) => r.status == 'active')
            .toList()
          ..sort((a, b) => a.tierOrder.compareTo(b.tierOrder));

        final shareText = tr('bonus_share_text', {'link': link, 'code': code});
        final encodedText = Uri.encodeComponent(shareText);
        final encodedLink = Uri.encodeComponent(link);
        final encodedShort = Uri.encodeComponent(tr('bonus_share_short'));

        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.86),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primaryForest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(LucideIcons.sparkles, color: AppColors.accentLime, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('bonus_guide_title'),
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: titleColor),
                          ),
                          Text(
                            tr('bonus_guide_sub_named', {'name': firstName}),
                            style: TextStyle(fontSize: 11.5, color: mutedColor),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(LucideIcons.x, size: 19, color: mutedColor),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.primaryForest, Color(0xFF0A3D2C)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(LucideIcons.userPlus, color: AppColors.accentLime, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            tr('bonus_invite_badge'),
                            style: const TextStyle(
                              color: AppColors.accentLime,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr('bonus_invite_headline', {
                          'name': firstName,
                          'bonus': bonusStr,
                          'pct': pctStr,
                          'max': '${wp.referralMaxFundings}',
                        }),
                        style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.3),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tr('bonus_invite_body', {'pct': pctStr}),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5, height: 1.35),
                      ),
                      const SizedBox(height: 12),

                      // Live Link Preview Card (Logo + Headline + Subheadline + Message)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF042619),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.asset(
                                    'assets/images/logo.png',
                                    width: 34,
                                    height: 34,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      width: 34,
                                      height: 34,
                                      color: AppColors.primaryForest,
                                      child: const Icon(LucideIcons.wallet, color: AppColors.accentLime, size: 18),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'PAYLENZE',
                                        style: TextStyle(
                                          color: AppColors.accentLime,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1.0,
                                        ),
                                      ),
                                      Text(
                                        tr('bonus_preview_headline'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            Text(
                              tr('bonus_preview_body'),
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11, height: 1.32),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Referral Link box
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('bonus_your_ref_link'),
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 9.5, fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    link,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: AppColors.accentLime, fontSize: 12.5, fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                            TextButton.icon(
                              onPressed: !hasCode
                                  ? null
                                  : () {
                                      Clipboard.setData(ClipboardData(text: link));
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(context.trRead('bonus_ref_link_copied')),
                                          duration: const Duration(seconds: 2),
                                        ),
                                      );
                                    },
                              icon: const Icon(LucideIcons.copy, color: Colors.white, size: 15),
                              label: Text(
                                tr('copy'),
                                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Referral Code pill
                      Row(
                        children: [
                          Text(
                            tr('bonus_code_label'),
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5),
                          ),
                          Text(
                            code,
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w900, letterSpacing: 1.1),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: !hasCode
                                ? null
                                : () {
                                    Clipboard.setData(ClipboardData(text: code));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(context.trRead('bonus_ref_code_copied')),
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  },
                            child: Icon(LucideIcons.copy, color: AppColors.accentLime.withValues(alpha: 0.85), size: 13.5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Direct social share buttons
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _socialChip(
                            label: 'WhatsApp',
                            icon: LucideIcons.messageCircle,
                            bg: const Color(0xFF25D366),
                            fg: Colors.white,
                            onTap: !hasCode
                                ? null
                                : () => _openExternalUrl(context, 'https://wa.me/?text=$encodedText'),
                          ),
                          _socialChip(
                            label: 'Telegram',
                            icon: LucideIcons.send,
                            bg: const Color(0xFF229ED9),
                            fg: Colors.white,
                            onTap: !hasCode
                                ? null
                                : () => _openExternalUrl(context, 'https://t.me/share/url?url=$encodedLink&text=$encodedShort'),
                          ),
                          _socialChip(
                            label: 'Facebook',
                            icon: LucideIcons.share2,
                            bg: const Color(0xFF1877F2),
                            fg: Colors.white,
                            onTap: !hasCode
                                ? null
                                : () => _openExternalUrl(context, 'https://www.facebook.com/sharer/sharer.php?u=$encodedLink'),
                          ),
                          _socialChip(
                            label: 'X / Twitter',
                            icon: LucideIcons.atSign,
                            bg: Colors.black,
                            fg: Colors.white,
                            onTap: !hasCode
                                ? null
                                : () => _openExternalUrl(context, 'https://twitter.com/intent/tweet?text=$encodedText'),
                          ),
                          _socialChip(
                            label: tr('bonus_more_apps'),
                            icon: LucideIcons.share,
                            bg: AppColors.accentLime,
                            fg: AppColors.primaryForest,
                            onTap: !hasCode ? null : () => Share.share(shareText),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tr('bonus_ref_stats', {
                          'count': '${wp.referralsCount}',
                          'earned': CurrencyFormatter.format(wp.referralCommissionEarned),
                        }),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  tr('bonus_quick_ways', {'name': firstName}),
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: titleColor),
                ),
                const SizedBox(height: 8),
                if (activeRules.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
                    child: Text(
                      tr('bonus_quick_empty'),
                      style: TextStyle(fontSize: 12, color: mutedColor),
                    ),
                  )
                else ...[
                  ...activeRules.take(4).map((r) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
                        child: Row(
                          children: [
                            Icon(LucideIcons.checkCircle, size: 16, color: isDark ? AppColors.accentLime : AppColors.primaryForest),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                r.localizedInstructionalTitle(CurrencyFormatter.format, tr),
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: titleColor),
                              ),
                            ),
                          ],
                        ),
                      )),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      BonusRulesModal.show(
                        context,
                        bonusBalance: wp.bonusBalance,
                        cashbackBalance: wp.cashbackBalance,
                        rules: wp.bonusRules,
                        isBalanceVisible: wp.isBalanceVisible,
                      );
                    },
                    child: Text(tr('bonus_view_all_tasks'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _socialChip({
    required String label,
    required IconData icon,
    required Color bg,
    required Color fg,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniConfettiSpark {
  final double angle;
  final double dist;
  final double size;
  final Color color;
  final bool isCircle;
  final double spinSign;

  const _MiniConfettiSpark({
    required this.angle,
    required this.dist,
    required this.size,
    required this.color,
    required this.isCircle,
    required this.spinSign,
  });
}

class _TopBonusToastOverlay extends StatefulWidget {
  final String title;
  final String subtitle;
  final String ctaLabel;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  const _TopBonusToastOverlay({
    required this.title,
    required this.subtitle,
    required this.ctaLabel,
    required this.onTap,
    required this.onDismiss,
  });

  @override
  State<_TopBonusToastOverlay> createState() => _TopBonusToastOverlayState();
}

class _TopBonusToastOverlayState extends State<_TopBonusToastOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _slideCtrl;
  late final AnimationController _confettiCtrl;
  late final AnimationController _lifeCtrl;
  late final List<_MiniConfettiSpark> _sparks;
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    final rng = math.Random();
    const palette = <Color>[
      AppColors.accentLime,
      AppColors.successGreen,
      Color(0xFF34D399),
      Color(0xFF86EFAC),
      Colors.white,
    ];
    _sparks = List.generate(34, (i) {
      return _MiniConfettiSpark(
        angle: rng.nextDouble() * math.pi,
        dist: 48 + rng.nextDouble() * 145,
        size: 4.5 + rng.nextDouble() * 4.5,
        color: palette[rng.nextInt(palette.length)],
        isCircle: rng.nextBool(),
        spinSign: i.isEven ? 1.0 : -1.0,
      );
    });

    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
      reverseDuration: const Duration(milliseconds: 340),
    )..forward();

    _confettiCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    )..forward();

    _lifeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 8500),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _startExit();
        }
      })
      ..forward();
  }

  Future<void> _startExit() async {
    if (_exiting || !mounted) return;
    _exiting = true;
    await _slideCtrl.reverse();
    widget.onDismiss();
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    _confettiCtrl.dispose();
    _lifeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top + 10;
    final slideAnim = Tween<Offset>(
      begin: const Offset(0, -1.25),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _slideCtrl,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    ));
    final scaleAnim = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOutCubic),
    );
    final fadeAnim = CurvedAnimation(
      parent: _slideCtrl,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );

    return Positioned(
      top: topPad,
      left: 0,
      right: 0,
      child: Material(
        color: Colors.transparent,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: 16,
              left: 0,
              right: 0,
              height: 200,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _confettiCtrl,
                  builder: (context, child) => CustomPaint(
                    painter: _MiniConfettiPainter(
                      t: _confettiCtrl.value,
                      sparks: _sparks,
                    ),
                  ),
                ),
              ),
            ),
            SlideTransition(
              position: slideAnim,
              child: FadeTransition(
                opacity: fadeAnim,
                child: ScaleTransition(
                  scale: scaleAnim,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Dismissible(
                        key: const ValueKey('top_bonus_toast'),
                        direction: DismissDirection.up,
                        onDismissed: (_) => widget.onDismiss(),
                        child: GestureDetector(
                          onTap: widget.onTap,
                          child: Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [AppColors.primaryForest, Color(0xFF0A3D2C)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppColors.accentLime.withValues(alpha: 0.55),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.34),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 11, 10, 10),
                                  child: Row(
                                    children: [
                                      Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: AppColors.accentLime.withValues(alpha: 0.16),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: const Icon(
                                              LucideIcons.gift,
                                              color: AppColors.accentLime,
                                              size: 20,
                                            ),
                                          ),
                                          Positioned(
                                            top: -4,
                                            right: -4,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                              decoration: BoxDecoration(
                                                color: AppColors.errorRed,
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(color: AppColors.primaryForest, width: 1.4),
                                              ),
                                              child: const Text(
                                                '1',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              widget.title,
                                              style: const TextStyle(
                                                color: AppColors.accentLime,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              widget.subtitle,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Colors.white.withValues(alpha: 0.9),
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: AppColors.accentLime,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          widget.ctaLabel,
                                          style: const TextStyle(
                                            color: AppColors.primaryForest,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      GestureDetector(
                                        onTap: _startExit,
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Icon(
                                            LucideIcons.x,
                                            size: 16,
                                            color: Colors.white.withValues(alpha: 0.7),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                AnimatedBuilder(
                                  animation: _lifeCtrl,
                                  builder: (context, child) => LinearProgressIndicator(
                                    value: 1.0 - _lifeCtrl.value,
                                    minHeight: 3,
                                    backgroundColor: Colors.white.withValues(alpha: 0.10),
                                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accentLime),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniConfettiPainter extends CustomPainter {
  final double t;
  final List<_MiniConfettiSpark> sparks;

  const _MiniConfettiPainter({required this.t, required this.sparks});

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width / 2, 10);
    final eased = Curves.easeOutCubic.transform(t);
    final fade = (1.0 - t).clamp(0.0, 1.0);
    final paint = Paint()..style = PaintingStyle.fill;

    for (final s in sparks) {
      final dx = math.cos(s.angle) * s.dist * eased * 1.35;
      final dy = math.sin(s.angle) * s.dist * eased + (t * t * 38);
      paint.color = s.color.withValues(alpha: fade * 0.92);
      canvas.save();
      canvas.translate(origin.dx + dx, origin.dy + dy);
      canvas.rotate(t * 7 * s.spinSign);
      if (s.isCircle) {
        canvas.drawCircle(Offset.zero, s.size * 0.48, paint);
      } else {
        canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: s.size, height: s.size * 0.55),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _MiniConfettiPainter oldDelegate) =>
      oldDelegate.t != t;
}
