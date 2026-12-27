import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';

enum CoachmarkPlacement { auto, top, bottom, left, right }

/// Definition of a single spotlight step inside [CoachmarkModal.showTour].
class CoachmarkStep {
  final GlobalKey targetKey;
  final String title;
  final String message;
  final String? badge;
  final CoachmarkPlacement placement;
  final double gap;
  final String? primaryActionLabel;
  final VoidCallback? onPrimaryAction;
  final bool allowTargetTap;
  final String? actionHint;

  const CoachmarkStep({
    required this.targetKey,
    required this.title,
    required this.message,
    this.badge,
    this.placement = CoachmarkPlacement.auto,
    this.gap = 48,
    this.primaryActionLabel,
    this.onPrimaryAction,
    this.allowTargetTap = false,
    this.actionHint,
  });
}

/// Reusable spotlight + curved-arrow instructional modal (single tip or multi-step guided tour).
///
/// Key UX guarantees:
/// - Illuminates the live target widget via a transparent spotlight hole so it is never covered.
/// - Automatically scrolls off-screen targets into view during multi-step tours.
/// - Positions the minimal card away from the target (`gap` >= 44px) with a curved glowing lime arrow.
/// - Never permanently dismisses unless the user intentionally checks
///   "Don't show this tip again" before closing. Closing without checking only
///   suppresses the guide for the current session.
class CoachmarkModal {
  static final Set<String> _dismissedThisSession = <String>{};
  static bool _isShowing = false;
  static String? _activeTipId;
  static VoidCallback? _activeAdvance;
  static void Function({bool markSessionDismissed, bool defer})? _activeDismiss;

  static bool get isShowing => _isShowing;
  static String? get activeTipId => _activeTipId;

  static String _prefsKey(String tipId) => 'coachmark_dismissed_$tipId';

  static Future<bool> shouldShow(String tipId) async {
    if (_dismissedThisSession.contains(tipId)) return false;
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_prefsKey(tipId)) ?? false);
  }

  /// Removes any active coachmark overlay (e.g., when switching tabs, disposing host, or opening a modal/picker).
  static void dismissActive({
    bool markSessionDismissed = false,
    bool defer = false,
  }) {
    _activeDismiss?.call(markSessionDismissed: markSessionDismissed, defer: defer);
  }

  /// Advances the currently active tour when the user acts on the highlighted control.
  static void advanceActive({String? onlyIfTipId}) {
    if (!_isShowing) return;
    if (onlyIfTipId != null && _activeTipId != onlyIfTipId) return;
    _activeAdvance?.call();
  }

  /// Checks whether the user permanently dismissed a tip (ignoring session-only pauses).
  static Future<bool> isPermanentlyDismissed(String tipId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsKey(tipId)) ?? false;
  }

  /// Clears all saved permanent dismissals so users can replay tips anytime.
  static Future<void> resetAll() async {
    _dismissedThisSession.clear();
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith('coachmark_dismissed_')).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
  }

  static Future<void> show(
    BuildContext context, {
    required String tipId,
    required GlobalKey targetKey,
    required String title,
    required String message,
    String? stepBadge,
    String? primaryActionLabel,
    VoidCallback? onPrimaryAction,
    CoachmarkPlacement placement = CoachmarkPlacement.auto,
    double gap = 54,
    bool forceShow = false,
  }) async {
    await showTour(
      context,
      tipId: tipId,
      forceShow: forceShow,
      steps: [
        CoachmarkStep(
          targetKey: targetKey,
          title: title,
          message: message,
          badge: stepBadge,
          placement: placement,
          gap: gap,
          primaryActionLabel: primaryActionLabel,
          onPrimaryAction: onPrimaryAction,
        ),
      ],
    );
  }

  /// Launches a sequential multi-step guided tour with Back / Next controls,
  /// optional pass-through target interaction (`allowTargetTap`), and intentional dismissal.
  static Future<void> showTour(
    BuildContext context, {
    required String tipId,
    required List<CoachmarkStep> steps,
    int startIndex = 0,
    bool forceShow = false,
  }) async {
    if (steps.isEmpty) return;
    if (_isShowing) {
      if (!forceShow) return;
      dismissActive(markSessionDismissed: false);
    }
    if (!forceShow && !(await shouldShow(tipId))) return;
    if (!context.mounted) return;

    final validSteps = steps
        .where((s) => s.targetKey.currentContext != null && s.targetKey.currentContext!.mounted)
        .toList();
    if (validSteps.isEmpty) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || !overlay.mounted) return;

    _isShowing = true;
    _activeTipId = tipId;
    OverlayEntry? entry;
    bool finished = false;

    void removeEntrySafely({bool defer = false}) {
      final toRemove = entry;
      entry = null;
      if (toRemove == null) return;
      void doRemove() {
        try {
          if (toRemove.mounted) {
            toRemove.remove();
          }
        } catch (_) {
          // Overlay may already be disposed during root route swaps.
        }
      }

      if (defer) {
        WidgetsBinding.instance.addPostFrameCallback((_) => doRemove());
      } else {
        doRemove();
      }
    }

    Future<void> finish({
      required bool dontShowAgain,
      bool markSessionDismissed = true,
      bool deferRemove = false,
      VoidCallback? afterClose,
    }) async {
      if (finished) return;
      finished = true;
      if (markSessionDismissed) {
        _dismissedThisSession.add(tipId);
      }
      // Always detach overlay and clear static refs immediately before any async prefs write
      // so concurrent route swaps or double-taps cannot hit deactivated elements.
      removeEntrySafely(defer: deferRemove);
      if (_activeTipId == tipId) {
        _isShowing = false;
        _activeTipId = null;
        _activeAdvance = null;
        _activeDismiss = null;
      }
      if (dontShowAgain) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(_prefsKey(tipId), true);
        } catch (_) {}
      }
      afterClose?.call();
    }

    _activeDismiss = ({bool markSessionDismissed = false, bool defer = false}) {
      finish(
        dontShowAgain: false,
        markSessionDismissed: markSessionDismissed,
        deferRemove: defer,
      );
    };

    entry = OverlayEntry(
      builder: (_) => _CoachmarkTourView(
        steps: validSteps,
        initialIndex: startIndex.clamp(0, validSteps.length - 1),
        onRegisterAdvance: (cb) => _activeAdvance = cb,
        onAutoDismiss: () => finish(
          dontShowAgain: false,
          markSessionDismissed: false,
          deferRemove: true,
        ),
        onFinish: (dontShowAgain, afterClose) => finish(
          dontShowAgain: dontShowAgain,
          markSessionDismissed: true,
          afterClose: afterClose,
        ),
      ),
    );

    if (overlay.mounted) {
      overlay.insert(entry!);
    } else {
      _isShowing = false;
      _activeTipId = null;
      _activeAdvance = null;
      _activeDismiss = null;
    }
  }
}

class _CoachmarkTourView extends StatefulWidget {
  final List<CoachmarkStep> steps;
  final int initialIndex;
  final void Function(VoidCallback advance) onRegisterAdvance;
  final VoidCallback onAutoDismiss;
  final void Function(bool dontShowAgain, VoidCallback? afterClose) onFinish;

  const _CoachmarkTourView({
    required this.steps,
    required this.initialIndex,
    required this.onRegisterAdvance,
    required this.onAutoDismiss,
    required this.onFinish,
  });

  @override
  State<_CoachmarkTourView> createState() => _CoachmarkTourViewState();
}

class _CoachmarkTourViewState extends State<_CoachmarkTourView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late int _index;
  bool _dontShowAgain = false;
  bool _nudge = false;
  bool _scrolling = false;
  Rect? _fallbackRect;
  Timer? _trackTimer;

  CoachmarkStep get _step => widget.steps[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..forward();
    widget.onRegisterAdvance(_handleExternalAdvance);
    _ensureTargetVisible();
    // Re-measure target periodically while visible so expanded sections or scrolls stay aligned.
    _trackTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      final ctx = _step.targetKey.currentContext;
      if (ctx == null || !ctx.mounted) {
        _trackTimer?.cancel();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onAutoDismiss();
        });
        return;
      }
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) return;
      final next = box.localToGlobal(Offset.zero) & box.size;
      if (_fallbackRect == null ||
          (next.top - _fallbackRect!.top).abs() > 2 ||
          (next.left - _fallbackRect!.left).abs() > 2 ||
          (next.width - _fallbackRect!.width).abs() > 2 ||
          (next.height - _fallbackRect!.height).abs() > 2) {
        setState(() => _fallbackRect = next);
      }
    });
  }

  void _handleExternalAdvance() {
    if (!mounted) return;
    if (_index < widget.steps.length - 1) {
      _goTo(_index + 1);
    } else {
      widget.onFinish(_dontShowAgain, null);
    }
  }

  @override
  void dispose() {
    _trackTimer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  Future<void> _ensureTargetVisible() async {
    final targetCtx = _step.targetKey.currentContext;
    if (targetCtx == null || !targetCtx.mounted) return;
    _scrolling = true;
    try {
      await Scrollable.ensureVisible(
        targetCtx,
        alignment: 0.35,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    } catch (_) {
      // Target is not inside a Scrollable (e.g. AppBar action) — no scroll needed.
    } finally {
      _scrolling = false;
      if (mounted) setState(() {});
    }
  }

  void _goTo(int nextIdx) {
    if (nextIdx < 0 || nextIdx >= widget.steps.length) return;
    setState(() {
      _index = nextIdx;
      _fallbackRect = null;
    });
    _ensureTargetVisible();
  }

  Rect _measureTarget(Size screen) {
    final ctx = _step.targetKey.currentContext;
    if (ctx != null && ctx.mounted) {
      try {
        final box = ctx.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize && box.attached) {
          final r = box.localToGlobal(Offset.zero) & box.size;
          _fallbackRect = r;
          return r;
        }
      } catch (_) {}
    }
    return _fallbackRect ?? Rect.fromCenter(center: screen.center(Offset.zero), width: 48, height: 48);
  }

  CoachmarkPlacement _resolvePlacement(Rect target, Size screen, EdgeInsets pad) {
    if (_step.placement != CoachmarkPlacement.auto) return _step.placement;
    final spaceAbove = target.top - pad.top;
    final spaceBelow = (screen.height - pad.bottom) - target.bottom;
    final spaceLeft = target.left - pad.left;
    final spaceRight = (screen.width - pad.right) - target.right;
    if (spaceBelow >= 235) return CoachmarkPlacement.bottom;
    if (spaceAbove >= 235) return CoachmarkPlacement.top;
    if (spaceLeft >= spaceRight && spaceLeft >= 240) return CoachmarkPlacement.left;
    if (spaceRight >= 240) return CoachmarkPlacement.right;
    return spaceBelow >= spaceAbove ? CoachmarkPlacement.bottom : CoachmarkPlacement.top;
  }

  void _handleBackdropTap() {
    setState(() => _nudge = true);
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _nudge = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    final pad = mq.padding;
    final target = _measureTarget(screen);
    final spotlight = target.inflate(6);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMulti = widget.steps.length > 1;
    final isFirst = _index == 0;
    final isLast = _index == widget.steps.length - 1;

    final cardWidth = math.min(316.0, screen.width - 32.0);
    const estimatedCardHeight = 220.0;
    final placement = _resolvePlacement(target, screen, pad);
    final gap = math.max(44.0, _step.gap);

    double left;
    double top;
    switch (placement) {
      case CoachmarkPlacement.bottom:
        left = (target.center.dx - cardWidth * 0.65)
            .clamp(16.0, math.max(16.0, screen.width - cardWidth - 16.0));
        top = (spotlight.bottom + gap)
            .clamp(pad.top + 16.0, math.max(pad.top + 16.0, screen.height - pad.bottom - estimatedCardHeight - 16.0));
        break;
      case CoachmarkPlacement.top:
        left = (target.center.dx - cardWidth * 0.5)
            .clamp(16.0, math.max(16.0, screen.width - cardWidth - 16.0));
        top = (spotlight.top - gap - estimatedCardHeight)
            .clamp(pad.top + 16.0, math.max(pad.top + 16.0, screen.height - pad.bottom - estimatedCardHeight - 16.0));
        break;
      case CoachmarkPlacement.left:
        left = (spotlight.left - gap - cardWidth).clamp(16.0, math.max(16.0, screen.width - cardWidth - 16.0));
        top = (target.center.dy - estimatedCardHeight * 0.45)
            .clamp(pad.top + 16.0, math.max(pad.top + 16.0, screen.height - pad.bottom - estimatedCardHeight - 16.0));
        break;
      case CoachmarkPlacement.right:
      case CoachmarkPlacement.auto:
        left = (spotlight.right + gap).clamp(16.0, math.max(16.0, screen.width - cardWidth - 16.0));
        top = (target.center.dy - estimatedCardHeight * 0.45)
            .clamp(pad.top + 16.0, math.max(pad.top + 16.0, screen.height - pad.bottom - estimatedCardHeight - 16.0));
        break;
    }

    final cardRect = Rect.fromLTWH(left, top, cardWidth, estimatedCardHeight);
    Offset arrowStart;
    Offset arrowEnd;
    Offset controlPoint;

    if (placement == CoachmarkPlacement.bottom) {
      arrowStart = Offset(
        (target.center.dx - 16).clamp(cardRect.left + 26, cardRect.right - 26),
        cardRect.top - 4,
      );
      arrowEnd = Offset(target.center.dx, spotlight.bottom + 5);
      controlPoint = Offset(arrowStart.dx - 20, (arrowStart.dy + arrowEnd.dy) * 0.5);
    } else if (placement == CoachmarkPlacement.top) {
      arrowStart = Offset(
        target.center.dx.clamp(cardRect.left + 26, cardRect.right - 26),
        cardRect.bottom + 4,
      );
      arrowEnd = Offset(target.center.dx, spotlight.top - 5);
      controlPoint = Offset(arrowStart.dx + 18, (arrowStart.dy + arrowEnd.dy) * 0.5);
    } else if (placement == CoachmarkPlacement.left) {
      arrowStart = Offset(cardRect.right + 4, target.center.dy.clamp(cardRect.top + 26, cardRect.bottom - 26));
      arrowEnd = Offset(spotlight.left - 5, target.center.dy);
      controlPoint = Offset((arrowStart.dx + arrowEnd.dx) * 0.5, arrowStart.dy - 18);
    } else {
      arrowStart = Offset(cardRect.left - 4, target.center.dy.clamp(cardRect.top + 26, cardRect.bottom - 26));
      arrowEnd = Offset(spotlight.right + 5, target.center.dy);
      controlPoint = Offset((arrowStart.dx + arrowEnd.dx) * 0.5, arrowStart.dy - 18);
    }

    final badgeText = _step.badge ??
        (isMulti ? '${_index + 1} / ${widget.steps.length}' : context.tr('tip_badge'));

    return FadeTransition(
      opacity: CurvedAnimation(parent: _anim, curve: Curves.easeOut),
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            // Visual dimmed scrim + glowing spotlight outline (never blocks target taps)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _SpotlightOverlayPainter(
                    spotlightRect: spotlight,
                    scrimColor: Colors.black.withValues(alpha: 0.62),
                  ),
                ),
              ),
            ),
            // Hit-blocking panels surround the spotlight hole so taps inside pass directly
            // through to the real button/switch/field when allowTargetTap is enabled.
            if (_step.allowTargetTap) ...[
              // Top strip
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: math.max(0, spotlight.top),
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _handleBackdropTap),
              ),
              // Bottom strip
              Positioned(
                left: 0,
                right: 0,
                top: spotlight.bottom.clamp(0.0, screen.height),
                bottom: 0,
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _handleBackdropTap),
              ),
              // Left strip
              Positioned(
                left: 0,
                width: math.max(0, spotlight.left),
                top: spotlight.top.clamp(0.0, screen.height),
                height: math.max(0, spotlight.height),
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _handleBackdropTap),
              ),
              // Right strip
              Positioned(
                left: spotlight.right.clamp(0.0, screen.width),
                right: 0,
                top: spotlight.top.clamp(0.0, screen.height),
                height: math.max(0, spotlight.height),
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _handleBackdropTap),
              ),
            ] else ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _handleBackdropTap,
                ),
              ),
              Positioned.fromRect(
                rect: spotlight,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {
                    if (_step.onPrimaryAction != null) {
                      widget.onFinish(_dontShowAgain, _step.onPrimaryAction);
                    } else if (isMulti && !isLast) {
                      _goTo(_index + 1);
                    } else {
                      widget.onFinish(_dontShowAgain, null);
                    }
                  },
                ),
              ),
            ],
            if (!_scrolling)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _PointerArrowPainter(
                      start: arrowStart,
                      end: arrowEnd,
                      control: controlPoint,
                      color: AppColors.accentLime,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: left,
              top: top,
              width: cardWidth,
              child: AnimatedScale(
                scale: _nudge ? 1.03 : 1.0,
                duration: const Duration(milliseconds: 140),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF141C1A) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.accentLime.withValues(alpha: isDark ? 0.55 : 0.9),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.accentLime,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badgeText,
                              style: const TextStyle(
                                color: Color(0xFF003824),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => widget.onFinish(_dontShowAgain, null),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                LucideIcons.x,
                                size: 17,
                                color: isDark ? Colors.white60 : AppColors.textGrey,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _step.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        _step.message,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: isDark ? const Color(0xFFB7C2C8) : AppColors.textGrey,
                        ),
                      ),
                      if (_step.allowTargetTap) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(LucideIcons.hand, size: 13, color: AppColors.accentLime),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _step.actionHint ?? context.tr('tour_act_hint'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _dontShowAgain = !_dontShowAgain),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: Checkbox(
                                  value: _dontShowAgain,
                                  activeColor: AppColors.primaryForest,
                                  checkColor: AppColors.accentLime,
                                  side: BorderSide(
                                    color: isDark ? Colors.white38 : Colors.grey.shade500,
                                  ),
                                  onChanged: (v) => setState(() => _dontShowAgain = v ?? false),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  context.tr('dont_show_again'),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark ? Colors.white70 : AppColors.textGrey,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (isMulti && !isFirst)
                            TextButton(
                              onPressed: () => _goTo(_index - 1),
                              style: TextButton.styleFrom(
                                foregroundColor: isDark ? Colors.white70 : AppColors.textGrey,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              child: Text(
                                context.tr('back'),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                              ),
                            )
                          else
                            TextButton(
                              onPressed: () => widget.onFinish(_dontShowAgain, null),
                              style: TextButton.styleFrom(
                                foregroundColor: isDark ? Colors.white70 : AppColors.textGrey,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              child: Text(
                                context.tr('got_it'),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                          const Spacer(),
                          if (_step.primaryActionLabel != null && _step.onPrimaryAction != null)
                            ElevatedButton.icon(
                              onPressed: () => widget.onFinish(_dontShowAgain, _step.onPrimaryAction),
                              icon: const Icon(LucideIcons.globe, size: 14),
                              label: Text(
                                _step.primaryActionLabel!,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryForest,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            )
                          else if (isMulti && !isLast)
                            ElevatedButton(
                              onPressed: () => _goTo(_index + 1),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryForest,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: Text(
                                context.tr('next'),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                            )
                          else if (isMulti && isLast)
                            ElevatedButton(
                              onPressed: () => widget.onFinish(_dontShowAgain, null),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryForest,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: Text(
                                context.tr('done'),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                        ],
                      ),
                    ],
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

class _SpotlightOverlayPainter extends CustomPainter {
  final Rect spotlightRect;
  final Color scrimColor;

  _SpotlightOverlayPainter({required this.spotlightRect, required this.scrimColor});

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(18.0, spotlightRect.shortestSide * 0.42);
    final full = Path()..addRect(Offset.zero & size);
    final hole = Path()..addRRect(RRect.fromRectAndRadius(spotlightRect, Radius.circular(radius)));
    final diff = Path.combine(PathOperation.difference, full, hole);
    canvas.drawPath(diff, Paint()..color = scrimColor);

    canvas.drawRRect(
      RRect.fromRectAndRadius(spotlightRect, Radius.circular(radius)),
      Paint()
        ..color = AppColors.accentLime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightOverlayPainter old) =>
      old.spotlightRect != spotlightRect || old.scrimColor != scrimColor;
}

class _PointerArrowPainter extends CustomPainter {
  final Offset start;
  final Offset end;
  final Offset control;
  final Color color;

  _PointerArrowPainter({
    required this.start,
    required this.end,
    required this.control,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;

    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);

    canvas.drawPath(path, glowPaint);
    canvas.drawPath(path, linePaint);

    final dir = end - control;
    final angle = math.atan2(dir.dy, dir.dx);
    const headLen = 13.0;
    const headAngle = 0.52;

    final p1 = Offset(
      end.dx - headLen * math.cos(angle - headAngle),
      end.dy - headLen * math.sin(angle - headAngle),
    );
    final p2 = Offset(
      end.dx - headLen * math.cos(angle + headAngle),
      end.dy - headLen * math.sin(angle + headAngle),
    );

    final head = Path()
      ..moveTo(end.dx, end.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(head, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _PointerArrowPainter old) =>
      old.start != start || old.end != end || old.control != control;
}
