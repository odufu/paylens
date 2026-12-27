import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:mspay/core/constants/app_colors.dart';

class AnimatedLogoBorder extends StatefulWidget {
  final Widget child;
  final double scale;
  const AnimatedLogoBorder({super.key, required this.child, this.scale = 1.0});

  @override
  State<AnimatedLogoBorder> createState() => _AnimatedLogoBorderState();
}

class _AnimatedLogoBorderState extends State<AnimatedLogoBorder>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final angle = _controller.value * 2.0 * math.pi;
        final pulse = 1.0 + 0.12 * math.sin(angle);
        final glow = 1.0 + 3.0 * (0.5 + 0.5 * math.sin(angle * 2.0));
        
        return Transform.rotate(
          angle: angle,
          child: Transform.scale(
            scale: pulse,
            child: Container(
              padding: EdgeInsets.all(24 * widget.scale),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.accentLime.withValues(alpha: 0.04 * glow),
                    blurRadius: 8.0 * glow * widget.scale,
                    spreadRadius: 1.0 * glow * widget.scale,
                  ),
                ],
                border: Border.all(
                  color: AppColors.accentLime.withValues(alpha: 0.1 + (0.15 * (glow / 4.0))),
                  width: (1.25 + (1.0 * (glow / 4.0))) * widget.scale,
                ),
              ),
              child: Transform.rotate(
                angle: -angle, // Keep the inner child logo perfectly upright
                child: widget.child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class BrandedSpinner extends StatelessWidget {
  final double radius;
  const BrandedSpinner({super.key, this.radius = 28});

  @override
  Widget build(BuildContext context) {
    final scale = radius / 40.0;
    return AnimatedLogoBorder(
      scale: scale,
      child: FintechWalletLensLogo(
        size: radius * 2,
        isAnimating: true,
      ),
    );
  }
}

class FintechWalletLensLogo extends StatefulWidget {
  final double size;
  final bool isAnimating;
  const FintechWalletLensLogo({
    super.key,
    this.size = 80,
    this.isAnimating = true,
  });

  @override
  State<FintechWalletLensLogo> createState() => _FintechWalletLensLogoState();
}

class _FintechWalletLensLogoState extends State<FintechWalletLensLogo>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    if (widget.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(FintechWalletLensLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isAnimating != oldWidget.isAnimating) {
      if (widget.isAnimating) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double size = widget.size;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 1. The Wallet Base (Stationary)
          CustomPaint(
            size: Size(size, size),
            painter: WalletBasePainter(
              walletColor: AppColors.primaryForest,
              accentColor: AppColors.accentLime,
              isDark: isDark,
            ),
          ),
          
          // 2. The Camera Lens (Rotates)
          RotationTransition(
            turns: _controller,
            child: CustomPaint(
              size: Size(size * 0.45, size * 0.45),
              painter: CameraLensPainter(
                accentColor: AppColors.accentLime,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WalletBasePainter extends CustomPainter {
  final Color walletColor;
  final Color accentColor;
  final bool isDark;

  WalletBasePainter({
    required this.walletColor,
    required this.accentColor,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final double w = size.width;
    final double h = size.height;

    // 1. Draw TWO slanted cards sticking out from the top (teal/accent green)
    // First card (back card, slightly more slanted/transparent or darker)
    paint.color = accentColor.withValues(alpha: 0.7);
    final pathCard1 = Path();
    pathCard1.moveTo(w * 0.28, h * 0.3);
    pathCard1.lineTo(w * 0.45, h * 0.12);
    pathCard1.lineTo(w * 0.85, h * 0.25);
    pathCard1.lineTo(w * 0.68, h * 0.43);
    pathCard1.close();
    canvas.drawPath(pathCard1, paint);

    // Second card (front card, slightly overlapping, brighter)
    paint.color = accentColor;
    final pathCard2 = Path();
    pathCard2.moveTo(w * 0.2, h * 0.32);
    pathCard2.lineTo(w * 0.35, h * 0.16);
    pathCard2.lineTo(w * 0.75, h * 0.28);
    pathCard2.lineTo(w * 0.6, h * 0.44);
    pathCard2.close();
    canvas.drawPath(pathCard2, paint);

    // 2. Draw Wallet Main Body (forest green)
    paint.color = walletColor;
    final walletRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.1, h * 0.26, w * 0.8, h * 0.62),
      Radius.circular(w * 0.12),
    );
    canvas.drawRRect(walletRRect, paint);

    // 3. Draw Wallet Flap / Strap (Right side)
    paint.color = const Color(0xFF011C13); // Darker shadow-like forest green
    final flapRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.72, h * 0.45, w * 0.18, h * 0.24),
      Radius.circular(w * 0.05),
    );
    canvas.drawRRect(flapRRect, paint);

    // 4. Draw Flap Accent Lock/Button
    paint.color = accentColor;
    canvas.drawCircle(Offset(w * 0.81, h * 0.57), w * 0.035, paint);

    // 5. Border around Wallet outline
    paint
      ..color = accentColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.018;
    canvas.drawRRect(walletRRect, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class CameraLensPainter extends CustomPainter {
  final Color accentColor;

  CameraLensPainter({required this.accentColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final double w = size.width;
    final double h = size.height;
    final center = Offset(w / 2, h / 2);

    // 1. Outer metallic ring
    paint.color = const Color(0xFF1E352F); // Metallic grey-green
    canvas.drawCircle(center, w * 0.5, paint);

    // 2. White outer highlights
    paint
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.03;
    canvas.drawCircle(center, w * 0.46, paint);

    // 3. Middle dark body
    paint
      ..color = const Color(0xFF0F1A1C)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, w * 0.4, paint);

    // 4. Accent ring inside lens
    paint
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.035;
    canvas.drawCircle(center, w * 0.32, paint);

    // 5. Inner Glass Reflection (shiny deep green/cyan)
    paint
      ..color = const Color(0xFF03261D)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, w * 0.25, paint);

    // 6. Draw Aperture Blades (Lines creating rotation effect)
    paint
      ..color = Colors.white.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.025;
    
    final double r = w * 0.25;
    for (int i = 0; i < 4; i++) {
      final double angle = i * math.pi / 2;
      final dx1 = center.dx + r * math.cos(angle);
      final dy1 = center.dy + r * math.sin(angle);
      final dx2 = center.dx + r * 0.6 * math.cos(angle + 0.5);
      final dy2 = center.dy + r * 0.6 * math.sin(angle + 0.5);
      canvas.drawLine(Offset(dx1, dy1), Offset(dx2, dy2), paint);
    }

    // 7. Glass Glare reflection spots (makes it feel 3D and shiny)
    paint
      ..color = Colors.white.withValues(alpha: 0.7)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(center.dx - w * 0.08, center.dy - h * 0.08), w * 0.06, paint);
    canvas.drawCircle(Offset(center.dx + w * 0.1, center.dy + h * 0.1), w * 0.03, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class PulsingProgressBar extends StatefulWidget {
  final double progress;
  final bool completed;
  final double height;
  final Color? trackColor;
  final Color? completedColor;
  final bool pulseTrackWhenEmpty;
  final bool isDark;

  const PulsingProgressBar({
    super.key,
    required this.progress,
    required this.completed,
    this.height = 9,
    this.trackColor,
    this.completedColor,
    this.pulseTrackWhenEmpty = false,
    this.isDark = true,
  });

  @override
  State<PulsingProgressBar> createState() => _PulsingProgressBarState();
}

class _PulsingProgressBarState extends State<PulsingProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1550),
    );
    if (!widget.completed) {
      _pulseCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(PulsingProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.completed != oldWidget.completed) {
      if (widget.completed) {
        _pulseCtrl.stop();
      } else {
        _pulseCtrl.repeat();
      }
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fillFactor = widget.completed ? 1.0 : widget.progress.clamp(0.0, 1.0);
    final effectiveTrackColor = widget.trackColor ?? Colors.white.withValues(alpha: 0.14);

    if (widget.completed && widget.completedColor != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: double.infinity,
          height: widget.height,
          color: widget.completedColor,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: double.infinity,
        height: widget.height,
        color: effectiveTrackColor,
        child: AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, _) {
            // Sweeps cleanly from start (0%) to the current edge over 0..0.78,
            // then pauses briefly so the pulse feels rhythmic and alive.
            final rawT = _pulseCtrl.value;
            final sweepT = rawT <= 0.78 ? (rawT / 0.78) : 1.0;
            final showPulse = !widget.completed && rawT <= 0.78;
            final center = -0.35 + sweepT * 1.70;
            final trackPulseColor = widget.isDark
                ? AppColors.accentLime.withValues(alpha: 0.22)
                : AppColors.primaryForest.withValues(alpha: 0.18);

            return Stack(
              fit: StackFit.expand,
              children: [
                if (widget.pulseTrackWhenEmpty && fillFactor <= 0.01 && showPulse)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: [
                          (center - 0.28).clamp(0.0, 1.0),
                          center.clamp(0.0, 1.0),
                          (center + 0.22).clamp(0.0, 1.0),
                        ],
                        colors: [
                          trackPulseColor.withValues(alpha: 0.0),
                          trackPulseColor,
                          trackPulseColor.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                if (fillFactor > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: fillFactor,
                      heightFactor: 1.0,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Color(0xFF15803D),
                                  Color(0xFF22C55E),
                                  AppColors.accentLime,
                                ],
                              ),
                            ),
                          ),
                          if (showPulse)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  stops: [
                                    (center - 0.30).clamp(0.0, 1.0),
                                    center.clamp(0.0, 1.0),
                                    (center + 0.24).clamp(0.0, 1.0),
                                  ],
                                  colors: [
                                    Colors.white.withValues(alpha: 0.0),
                                    Colors.white.withValues(alpha: 0.58),
                                    Colors.white.withValues(alpha: 0.0),
                                  ],
                                ),
                              ),
                            ),
                          if (!widget.completed && fillFactor > 0.04)
                            Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                width: 7,
                                height: widget.height,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withValues(alpha: 0.85),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.accentLime.withValues(alpha: 0.75),
                                      blurRadius: 6,
                                      spreadRadius: 1,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class BrandedLoadingOverlay {
  static bool _isVisible = false;
  static BuildContext? _dialogContext;
  static Timer? _autoTimer;
  static final ValueNotifier<String> _messageNotifier =
      ValueNotifier<String>('Processing...');
  static final ValueNotifier<String?> _subtitleNotifier =
      ValueNotifier<String?>(null);
  static final ValueNotifier<double> _progressNotifier =
      ValueNotifier<double>(0.10);
  static final ValueNotifier<bool> _completedNotifier =
      ValueNotifier<bool>(false);

  static String _autoStageReport(double value, bool completed) {
    if (completed || value >= 0.995) return 'Transaction confirmed & ready';
    if (value < 0.28) return 'Securing request & checking wallet...';
    if (value < 0.55) return 'Connecting to vending gateway...';
    if (value < 0.78) return 'Submitting order to network...';
    if (value < 0.87) return 'Processing with operator...';
    if (value < 0.93) return 'Verifying delivery status...';
    return 'Almost done — finalizing response...';
  }

  static void _stopAutoTimer() {
    _autoTimer?.cancel();
    _autoTimer = null;
  }

  /// Fast acceleration from 0% -> 85% (~1.6-2.0s), then gentle creep up to 95%
  /// while the pulsing gradient shows ongoing activity. Never hits 100% until
  /// [showSuccess] is called.
  static void _startAutoTimer() {
    _stopAutoTimer();
    _autoTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (!_isVisible || _completedNotifier.value) return;
      final current = _progressNotifier.value;
      if (current < 0.85) {
        final step = 0.044 + (0.85 - current) * 0.068;
        _progressNotifier.value = (current + step).clamp(0.0, 0.85);
      } else if (current < 0.91) {
        _progressNotifier.value = (current + 0.0065).clamp(0.0, 0.91);
      } else if (current < 0.95) {
        _progressNotifier.value = (current + 0.0018).clamp(0.0, 0.95);
      }
    });
  }

  /// Shows the loading overlay once; subsequent calls update message & progress
  /// in place instead of stacking non-dismissible dialogs.
  static void show(
    BuildContext context, {
    String message = 'Processing...',
    String? subtitle,
    double? progress,
  }) {
    _messageNotifier.value = message;
    _subtitleNotifier.value = subtitle;
    if (progress != null) {
      _completedNotifier.value = false;
      final target = progress.clamp(0.08, 0.95);
      if (!_isVisible || target > _progressNotifier.value) {
        _progressNotifier.value = target;
      }
    } else if (!_isVisible) {
      _completedNotifier.value = false;
      _progressNotifier.value = 0.14;
    }

    if (_isVisible) {
      if (_autoTimer == null && !_completedNotifier.value) {
        _startAutoTimer();
      }
      return;
    }
    _isVisible = true;
    _startAutoTimer();

    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (dialogContext) {
        _dialogContext = dialogContext;
        return PopScope(
          canPop: false,
          child: Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: Center(
              child: Container(
                width: 288,
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1614).withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: _completedNotifier,
                      builder: (_, completed, _) => AnimatedSwitcher(
                        duration: const Duration(milliseconds: 340),
                        switchInCurve: Curves.easeOutBack,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, anim) => ScaleTransition(
                          scale: anim,
                          child: FadeTransition(opacity: anim, child: child),
                        ),
                        child: completed
                            ? Container(
                                key: const ValueKey('done_check'),
                                width: 78,
                                height: 78,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF16A34A), Color(0xFF4ADE80)],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF4ADE80).withValues(alpha: 0.45),
                                      blurRadius: 22,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.check_rounded,
                                  color: Colors.white,
                                  size: 44,
                                ),
                              )
                            : const BrandedSpinner(
                                key: ValueKey('loading_spinner'),
                                radius: 28,
                              ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ValueListenableBuilder<double>(
                      valueListenable: _progressNotifier,
                      builder: (_, targetProgress, _) => TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0.0, end: targetProgress),
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        builder: (_, value, _) {
                          final pct = (value * 100).round().clamp(0, 100);
                          return ValueListenableBuilder<bool>(
                            valueListenable: _completedNotifier,
                            builder: (_, completed, _) => Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                PulsingProgressBar(
                                  progress: value,
                                  completed: completed,
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ValueListenableBuilder<String>(
                                      valueListenable: _messageNotifier,
                                      builder: (_, msg, _) => Expanded(
                                        child: Text(
                                          msg,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '$pct%',
                                      style: TextStyle(
                                        color: completed || pct >= 100
                                            ? const Color(0xFF4ADE80)
                                            : AppColors.accentLime,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                ValueListenableBuilder<String?>(
                                  valueListenable: _subtitleNotifier,
                                  builder: (_, customSub, _) => AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    child: Text(
                                      customSub ?? _autoStageReport(value, completed),
                                      key: ValueKey(customSub ?? _autoStageReport(value, completed)),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: completed
                                            ? const Color(0xFF86EFAC)
                                            : Colors.white.withValues(alpha: 0.72),
                                        fontSize: 11.2,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ).whenComplete(() {
      _stopAutoTimer();
      _isVisible = false;
      _dialogContext = null;
      _completedNotifier.value = false;
      _subtitleNotifier.value = null;
    });
  }

  /// Updates message, optional subtitle, and/or minimum progress (0.0..1.0)
  /// on the visible overlay. Auto-progression continues smoothly past it.
  static void update(
    BuildContext context, {
    String? message,
    String? subtitle,
    double? progress,
  }) {
    if (message != null) _messageNotifier.value = message;
    if (subtitle != null) _subtitleNotifier.value = subtitle;
    if (progress != null) {
      _completedNotifier.value = false;
      final target = progress.clamp(0.08, 0.95);
      if (target > _progressNotifier.value) {
        _progressNotifier.value = target;
      }
    }
    if (!_isVisible && context.mounted) {
      show(
        context,
        message: message ?? _messageNotifier.value,
        subtitle: subtitle,
        progress: progress,
      );
    }
  }

  /// Fills the progress bar to 100%, morphs the spinner into a success checkmark,
  /// waits briefly so the customer sees completion, then hides the overlay.
  static Future<void> showSuccess(
    BuildContext context, {
    String message = 'Completed!',
    String? subtitle,
    Duration holdDuration = const Duration(milliseconds: 900),
  }) async {
    _stopAutoTimer();
    _messageNotifier.value = message;
    _subtitleNotifier.value = subtitle ?? 'Transaction confirmed & ready';
    _progressNotifier.value = 1.0;
    _completedNotifier.value = true;
    if (!_isVisible && context.mounted) {
      show(context, message: message, subtitle: subtitle, progress: 1.0);
      _progressNotifier.value = 1.0;
      _completedNotifier.value = true;
    }
    await Future.delayed(holdDuration);
    if (context.mounted) {
      hide(context);
    } else {
      dismiss();
    }
  }

  /// Safely dismisses the root loading overlay even if the calling screen
  /// was already unmounted (e.g. during sign-out or auth-state navigation).
  static void dismiss() {
    _stopAutoTimer();
    if (!_isVisible) {
      _completedNotifier.value = false;
      _subtitleNotifier.value = null;
      return;
    }
    final ctx = _dialogContext;
    _isVisible = false;
    _dialogContext = null;
    _completedNotifier.value = false;
    _subtitleNotifier.value = null;
    try {
      if (ctx != null && ctx.mounted) {
        Navigator.of(ctx, rootNavigator: true).pop();
      }
    } catch (e) {
      debugPrint('BrandedLoadingOverlay.dismiss skipped: $e');
    }
  }

  static void hide(BuildContext context) {
    _stopAutoTimer();
    if (!_isVisible) {
      _completedNotifier.value = false;
      _subtitleNotifier.value = null;
      return;
    }
    final ctx = _dialogContext;
    _isVisible = false;
    _dialogContext = null;
    _completedNotifier.value = false;
    _subtitleNotifier.value = null;
    try {
      if (ctx != null && ctx.mounted) {
        Navigator.of(ctx, rootNavigator: true).pop();
      } else if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      debugPrint('BrandedLoadingOverlay.hide skipped: $e');
    }
  }
}

class FailureDialog extends StatelessWidget {
  final String title;
  final String message;
  final String ticketId;

  const FailureDialog({
    super.key,
    required this.title,
    required this.message,
    required this.ticketId,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String message,
    required String ticketId,
  }) {
    return showDialog(
      context: context,
      builder: (context) => FailureDialog(
        title: title,
        message: message,
        ticketId: ticketId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF161E1A) : Colors.white;
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    
    return AlertDialog(
      backgroundColor: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      icon: const Icon(
        Icons.error_outline_rounded,
        color: Colors.redAccent,
        size: 48,
      ),
      title: Text(
        title,
        style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? Colors.white70 : Colors.black87,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.2)),
            ),
            child: Text(
              'Support Ticket: $ticketId',
              style: const TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryForest)),
        ),
      ],
    );
  }
}

class PendingDialog extends StatelessWidget {
  final String title;
  final String message;
  final String ticketId;

  const PendingDialog({
    super.key,
    required this.title,
    required this.message,
    required this.ticketId,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String message,
    required String ticketId,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PendingDialog(
        title: title,
        message: message,
        ticketId: ticketId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF161E1A) : Colors.white;
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    
    return AlertDialog(
      backgroundColor: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      icon: const Icon(
        Icons.hourglass_empty_rounded,
        color: Colors.amber,
        size: 48,
      ),
      title: Text(
        title,
        style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? Colors.white70 : Colors.black87,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.2)),
            ),
            child: Text(
              'Audit Ticket: $ticketId',
              style: const TextStyle(
                color: Colors.amber,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryForest)),
        ),
      ],
    );
  }
}
