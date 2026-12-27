import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/wallet/data/models/bonus_unlock_rule_model.dart';
import 'bonus_chime.dart';

/// Root-overlay celebratory popup with confetti burst, chime, customer name personalization,
/// localization (en/ha/ig/yo), and automatic close.
class BonusUnlockCelebrationModal extends StatefulWidget {
  final List<BonusUnlockRuleModel> completedRules;
  final String? customerName;
  final String? customHeading;
  final String? customSubtitle;
  final String? customAmountLabel;
  final String? customFooterLabel;
  final Duration autoCloseDuration;
  final VoidCallback? onDismiss;

  const BonusUnlockCelebrationModal({
    super.key,
    this.completedRules = const [],
    this.customerName,
    this.customHeading,
    this.customSubtitle,
    this.customAmountLabel,
    this.customFooterLabel,
    this.autoCloseDuration = const Duration(milliseconds: 5200),
    this.onDismiss,
  });

  static OverlayEntry? _activeOverlay;

  /// Displays the celebration strictly on top of all routes via [rootOverlay].
  static Future<void> showOverlay(
    OverlayState overlay, {
    List<BonusUnlockRuleModel> completedRules = const [],
    String? customerName,
    String? customHeading,
    String? customSubtitle,
    String? customAmountLabel,
    String? customFooterLabel,
    Duration autoCloseDuration = const Duration(milliseconds: 5200),
  }) {
    _activeOverlay?.remove();
    _activeOverlay = null;

    final completer = Completer<void>();
    late OverlayEntry entry;

    void dismiss() {
      if (identical(_activeOverlay, entry)) {
        entry.remove();
        _activeOverlay = null;
      }
      if (!completer.isCompleted) completer.complete();
    }

    entry = OverlayEntry(
      builder: (_) => Material(
        color: Colors.transparent,
        child: BonusUnlockCelebrationModal(
          completedRules: completedRules,
          customerName: customerName,
          customHeading: customHeading,
          customSubtitle: customSubtitle,
          customAmountLabel: customAmountLabel,
          customFooterLabel: customFooterLabel,
          autoCloseDuration: autoCloseDuration,
          onDismiss: dismiss,
        ),
      ),
    );
    _activeOverlay = entry;
    overlay.insert(entry);
    return completer.future;
  }

  static Future<void> show(
    BuildContext context, {
    required List<BonusUnlockRuleModel> completedRules,
    String? customerName,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) {
      return showOverlay(
        overlay,
        completedRules: completedRules,
        customerName: customerName,
      );
    }
    return showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => BonusUnlockCelebrationModal(
        completedRules: completedRules,
        customerName: customerName,
      ),
    );
  }

  @override
  State<BonusUnlockCelebrationModal> createState() =>
      _BonusUnlockCelebrationModalState();
}

class _ConfettiPiece {
  final double x;
  final double speed;
  final double drift;
  final double size;
  final double spin;
  final double phase;
  final Color color;
  final bool isCircle;

  const _ConfettiPiece({
    required this.x,
    required this.speed,
    required this.drift,
    required this.size,
    required this.spin,
    required this.phase,
    required this.color,
    required this.isCircle,
  });
}

class _BonusUnlockCelebrationModalState
    extends State<BonusUnlockCelebrationModal>
    with TickerProviderStateMixin {
  late final AnimationController _confettiCtrl;
  late final AnimationController _cardCtrl;
  late final AnimationController _autoCloseCtrl;
  late final List<_ConfettiPiece> _pieces;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    final rng = math.Random();
    const palette = <Color>[
      AppColors.accentLime,
      AppColors.successGreen,
      AppColors.primaryForest,
      Color(0xFF34D399),
      Color(0xFF86EFAC),
      Colors.white,
    ];
    _pieces = List.generate(78, (_) {
      return _ConfettiPiece(
        x: rng.nextDouble(),
        speed: 0.65 + rng.nextDouble() * 0.95,
        drift: (rng.nextDouble() - 0.5) * 0.35,
        size: 6 + rng.nextDouble() * 7,
        spin: (rng.nextDouble() - 0.5) * 10,
        phase: rng.nextDouble() * 0.35,
        color: palette[rng.nextInt(palette.length)],
        isCircle: rng.nextBool(),
      );
    });

    _confettiCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat();

    _cardCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..forward();

    _autoCloseCtrl = AnimationController(
      vsync: this,
      duration: widget.autoCloseDuration,
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _close();
        }
      })
      ..forward();

    playBonusCelebrationSound();
  }

  void _close() {
    if (_dismissed) return;
    _dismissed = true;
    if (widget.onDismiss != null) {
      widget.onDismiss!();
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _confettiCtrl.dispose();
    _cardCtrl.dispose();
    _autoCloseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    String? rawName = widget.customerName;
    if (rawName == null || rawName.trim().isEmpty) {
      try {
        rawName = Provider.of<AuthProvider>(context, listen: false).userFullName;
      } catch (_) {}
    }
    final firstName = BonusUnlockRuleModel.firstNameFrom(rawName);

    final isBonus = widget.customHeading == null;
    final totalUnlocked = widget.completedRules.fold<double>(
      0.0,
      (sum, r) => sum + (r.unlockedActual > 0 ? r.unlockedActual : r.unlockAmount),
    );
    final heading = widget.customHeading ??
        tr('bonus_celeb_heading', {'name': firstName});
    final subtitle = widget.customSubtitle ?? tr('bonus_celeb_sub');
    final amountText = widget.customAmountLabel ?? '+${CurrencyFormatter.format(totalUnlocked)}';
    final footerText = widget.customFooterLabel ??
        (widget.completedRules.length == 1
            ? widget.completedRules.first.localizedInstructionalTitle(CurrencyFormatter.format, tr)
            : tr('bonus_celeb_multi', {'count': '${widget.completedRules.length}'}));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: _close,
            behavior: HitTestBehavior.opaque,
            child: Container(color: Colors.black.withValues(alpha: 0.52)),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _confettiCtrl,
              builder: (context, child) => CustomPaint(
                painter: _ConfettiPainter(
                  progress: _confettiCtrl.value,
                  pieces: _pieces,
                ),
              ),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ScaleTransition(
              scale: CurvedAnimation(
                parent: _cardCtrl,
                curve: Curves.elasticOut,
              ),
              child: FadeTransition(
                opacity: CurvedAnimation(
                  parent: _cardCtrl,
                  curve: const Interval(0.0, 0.5, curve: Curves.easeOut),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF131918) : Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: AppColors.accentLime.withValues(alpha: 0.6),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 32,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 26, 24, 18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [AppColors.accentLime, AppColors.successGreen],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.accentLime.withValues(alpha: 0.35),
                                      blurRadius: 22,
                                      spreadRadius: 3,
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  isBonus ? LucideIcons.partyPopper : LucideIcons.calendarCheck2,
                                  color: AppColors.primaryForest,
                                  size: 34,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                heading,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 20.5,
                                  fontWeight: FontWeight.w900,
                                  color: isDark ? Colors.white : AppColors.primaryForest,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                subtitle,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: isDark ? Colors.white70 : AppColors.textGrey,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryForest,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      amountText,
                                      style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.accentLime,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      footerText,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white.withValues(alpha: 0.88),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isBonus && widget.completedRules.length > 1) ...[
                                const SizedBox(height: 12),
                                ...widget.completedRules.take(3).map((r) => Padding(
                                      padding: const EdgeInsets.only(bottom: 5),
                                      child: Row(
                                        children: [
                                          const Icon(LucideIcons.checkCircle2, color: AppColors.successGreen, size: 15),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              r.localizedInstructionalTitle(CurrencyFormatter.format, tr),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: isDark ? Colors.white : AppColors.textDark,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '+${CurrencyFormatter.format(r.unlockedActual > 0 ? r.unlockedActual : r.unlockAmount)}',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.successGreen,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )),
                              ],
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: _close,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.accentLime,
                                    foregroundColor: AppColors.primaryForest,
                                    padding: const EdgeInsets.symmetric(vertical: 13),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  child: Text(
                                    tr('bonus_celeb_btn'),
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        AnimatedBuilder(
                          animation: _autoCloseCtrl,
                          builder: (context, child) => LinearProgressIndicator(
                            value: 1.0 - _autoCloseCtrl.value,
                            minHeight: 4,
                            backgroundColor: isDark ? Colors.white10 : Colors.grey.shade200,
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
      ],
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  final double progress;
  final List<_ConfettiPiece> pieces;

  const _ConfettiPainter({required this.progress, required this.pieces});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final p in pieces) {
      final t = (progress + p.phase) % 1.0;
      final x = (p.x + p.drift * math.sin(t * math.pi * 2)) * size.width;
      final y = -20 + t * p.speed * (size.height + 60);
      final opacity = (1.0 - (t * 0.45)).clamp(0.0, 1.0);
      paint.color = p.color.withValues(alpha: opacity);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * p.spin);
      if (p.isCircle) {
        canvas.drawCircle(Offset.zero, p.size * 0.45, paint);
      } else {
        canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.55),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
