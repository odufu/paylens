import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';

/// Holds details returned by `paystack-bank-transfer` Edge Function (`action: 'initiate'`).
class PaystackTransferSession {
  final String reference;
  final String accountNumber;
  final String accountName;
  final String bankName;
  final DateTime expiresAt;
  final double grossAmount;
  final double estimatedFee;
  final double estimatedNet;
  final String displayText;

  const PaystackTransferSession({
    required this.reference,
    required this.accountNumber,
    required this.accountName,
    required this.bankName,
    required this.expiresAt,
    required this.grossAmount,
    required this.estimatedFee,
    required this.estimatedNet,
    required this.displayText,
  });

  factory PaystackTransferSession.fromJson(Map<String, dynamic> json) {
    final parsedExp = DateTime.tryParse(json['account_expires_at']?.toString() ?? '')?.toLocal();
    return PaystackTransferSession(
      reference: (json['reference'] ?? '').toString(),
      accountNumber: (json['account_number'] ?? '').toString(),
      accountName: (json['account_name'] ?? 'PayLenze Checkout').toString(),
      bankName: (json['bank_name'] ?? 'Paystack Bank').toString(),
      expiresAt: parsedExp ?? DateTime.now().add(const Duration(minutes: 30)),
      grossAmount: (json['gross_amount'] as num?)?.toDouble() ?? 0.0,
      estimatedFee: (json['estimated_fee'] as num?)?.toDouble() ?? 0.0,
      estimatedNet: (json['estimated_net'] as num?)?.toDouble() ?? 0.0,
      displayText: (json['display_text'] ?? '').toString(),
    );
  }
}

enum _FundingModalState { waiting, success, failed, expired }

/// Shows the personalized Paystack temporary bank-transfer funding modal.
/// Returns `'success'`, `'fallback_checkout'`, `'regenerate'`, or `null` (closed).
Future<String?> showPaystackTransferModal(
  BuildContext context, {
  required PaystackTransferSession session,
  required String customerFirstName,
  required Future<void> Function() onFundedRefresh,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _PaystackTransferModal(
      session: session,
      customerFirstName: customerFirstName,
      onFundedRefresh: onFundedRefresh,
    ),
  );
}

class _PaystackTransferModal extends StatefulWidget {
  final PaystackTransferSession session;
  final String customerFirstName;
  final Future<void> Function() onFundedRefresh;

  const _PaystackTransferModal({
    required this.session,
    required this.customerFirstName,
    required this.onFundedRefresh,
  });

  @override
  State<_PaystackTransferModal> createState() => _PaystackTransferModalState();
}

class _PaystackTransferModalState extends State<_PaystackTransferModal>
    with TickerProviderStateMixin {
  Timer? _countdownTimer;
  Timer? _pollTimer;
  StreamSubscription? _realtimeSub;

  late final int _totalSeconds;
  late int _remainingSeconds;
  _FundingModalState _state = _FundingModalState.waiting;

  bool _isChecking = false;
  String? _copiedField;
  String? _failureReason;
  double? _actualFee;
  double? _actualNet;
  double? _newBalance;

  late final AnimationController _pulseCtrl;
  late final AnimationController _resultCtrl;

  @override
  void initState() {
    super.initState();
    final diff = widget.session.expiresAt.difference(DateTime.now()).inSeconds;
    _totalSeconds = math.max(diff, 60);
    _remainingSeconds = math.max(diff, 0);

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _resultCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );

    _startCountdown();
    _subscribeRealtime();
    _startAutoVerifyPoll();
  }

  void _startCountdown() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _state != _FundingModalState.waiting) return;
      final left = widget.session.expiresAt.difference(DateTime.now()).inSeconds;
      if (left <= 0) {
        setState(() {
          _remainingSeconds = 0;
          _state = _FundingModalState.expired;
          _failureReason = context.trRead('fund_expired_sub');
        });
        _stopWatchers();
        _resultCtrl.forward(from: 0);
      } else {
        setState(() => _remainingSeconds = left);
      }
    });
  }

  void _subscribeRealtime() {
    _realtimeSub = SupabaseService.client
        .from('wallet_funding_attempts')
        .stream(primaryKey: ['id'])
        .eq('reference', widget.session.reference)
        .listen(
          (rows) {
            if (!mounted || rows.isEmpty || _state != _FundingModalState.waiting) return;
            final row = rows.first;
            final st = (row['status'] ?? 'pending').toString().toLowerCase();
            if (st == 'success') {
              _transitionSuccess(
                fee: (row['gateway_fee'] as num?)?.toDouble() ?? widget.session.estimatedFee,
                net: (row['net_credited'] as num?)?.toDouble() ?? widget.session.estimatedNet,
                balance: null,
              );
            } else if (st == 'failed') {
              _transitionFailed((row['failure_reason'] ?? '').toString());
            } else if (st == 'expired') {
              setState(() {
                _state = _FundingModalState.expired;
                _failureReason = context.trRead('fund_expired_sub');
              });
              _stopWatchers();
              _resultCtrl.forward(from: 0);
            }
          },
          onError: (e) => debugPrint('Funding attempt realtime skipped: $e'),
        );
  }

  void _startAutoVerifyPoll() {
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && _state == _FundingModalState.waiting && !_isChecking) {
        _verifyNow(manual: false);
      }
    });
  }

  Future<void> _verifyNow({bool manual = true}) async {
    if (_isChecking || _state != _FundingModalState.waiting) return;
    setState(() => _isChecking = true);
    try {
      final res = await SupabaseService.client.functions.invoke(
        'paystack-bank-transfer',
        body: {'action': 'verify', 'reference': widget.session.reference},
      );
      if (!mounted) return;
      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
      final st = (data['status'] ?? 'pending').toString().toLowerCase();

      if (st == 'success') {
        await _transitionSuccess(
          fee: (data['gateway_fee'] as num?)?.toDouble() ?? widget.session.estimatedFee,
          net: (data['net_credited'] as num?)?.toDouble() ?? widget.session.estimatedNet,
          balance: (data['new_balance'] as num?)?.toDouble(),
        );
      } else if (st == 'failed') {
        _transitionFailed((data['failure_reason'] ?? '').toString());
      } else if (st == 'expired') {
        setState(() {
          _state = _FundingModalState.expired;
          _failureReason = context.trRead('fund_expired_sub');
        });
        _stopWatchers();
        _resultCtrl.forward(from: 0);
      } else if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.trRead('fund_still_waiting')),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${context.trRead('fund_check_err')}: $e'),
            backgroundColor: AppColors.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  Future<void> _transitionSuccess({
    required double fee,
    required double net,
    required double? balance,
  }) async {
    if (_state == _FundingModalState.success) return;
    _stopWatchers();
    setState(() {
      _state = _FundingModalState.success;
      _actualFee = fee;
      _actualNet = net;
      _newBalance = balance;
    });
    _resultCtrl.forward(from: 0);
    await widget.onFundedRefresh();
  }

  void _transitionFailed(String reason) {
    if (_state == _FundingModalState.failed) return;
    _stopWatchers();
    setState(() {
      _state = _FundingModalState.failed;
      _failureReason = reason.isNotEmpty ? reason : context.trRead('fund_failed_sub');
    });
    _resultCtrl.forward(from: 0);
  }

  void _stopWatchers() {
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    _realtimeSub?.cancel();
  }

  @override
  void dispose() {
    _stopWatchers();
    _pulseCtrl.dispose();
    _resultCtrl.dispose();
    super.dispose();
  }

  void _copy(String fieldKey, String value) {
    Clipboard.setData(ClipboardData(text: value));
    HapticFeedback.lightImpact();
    setState(() => _copiedField = fieldKey);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.trRead('fund_copied', {'field': fieldKey})),
        duration: const Duration(milliseconds: 1200),
        backgroundColor: AppColors.primaryForest,
      ),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _copiedField == fieldKey) {
        setState(() => _copiedField = null);
      }
    });
  }

  String _formatCountdown(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Color _timerColor() {
    if (_remainingSeconds <= 60) return AppColors.errorRed;
    if (_remainingSeconds <= 300) return Colors.orange;
    return AppColors.successGreen;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF12181C) : Colors.white;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
          margin: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 420),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            child: _state == _FundingModalState.waiting
                ? _buildWaitingView(isDark)
                : _state == _FundingModalState.success
                    ? _buildSuccessView(isDark)
                    : _buildFailureView(isDark, expired: _state == _FundingModalState.expired),
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingView(bool isDark) {
    final timerColor = _timerColor();
    final progress = (_remainingSeconds / _totalSeconds).clamp(0.0, 1.0);
    final surface = isDark ? const Color(0xFF1A2227) : const Color(0xFFF6FAF8);
    final border = isDark ? Colors.white12 : const Color(0xFFDCE7E1);
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    final muted = isDark ? Colors.white60 : AppColors.textGrey;
    final s = widget.session;

    return SingleChildScrollView(
      key: const ValueKey('waiting'),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: AppColors.primaryForest.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(LucideIcons.landmark, size: 20, color: AppColors.primaryForest),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('fund_modal_greeting', {'name': widget.customerFirstName}),
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: titleColor),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      context.tr('fund_modal_sub'),
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context, null),
                icon: Icon(LucideIcons.x, color: muted, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Live Countdown Pill + Progress Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: timerColor.withValues(alpha: isDark ? 0.14 : 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: timerColor.withValues(alpha: 0.35)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.timer, size: 16, color: timerColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.tr('fund_expires_in'),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: titleColor),
                      ),
                    ),
                    Text(
                      _formatCountdown(_remainingSeconds),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                        color: timerColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: timerColor.withValues(alpha: 0.18),
                    valueColor: AlwaysStoppedAnimation<Color>(timerColor),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Exact Transfer Amount Hero
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primaryForest, Color(0xFF045335)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('fund_send_exact').toUpperCase(),
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.accentLime, letterSpacing: 0.8),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        CurrencyFormatter.format(s.grossAmount),
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white),
                      ),
                      Text(
                        '${context.tr('wallet_receive')}: ${CurrencyFormatter.format(s.estimatedNet)}  (${context.tr('paystack_charge')}: −${CurrencyFormatter.format(s.estimatedFee)})',
                        style: const TextStyle(fontSize: 10.5, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _copy('Amount', s.grossAmount.toStringAsFixed(2)),
                  icon: Icon(
                    _copiedField == 'Amount' ? LucideIcons.check : LucideIcons.copy,
                    color: AppColors.accentLime,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Copyable Account Details Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Column(
              children: [
                _copyRow(
                  label: context.tr('fund_account_number'),
                  value: s.accountNumber,
                  fieldKey: 'Account Number',
                  isMono: true,
                  isHero: true,
                  titleColor: titleColor,
                  muted: muted,
                ),
                Divider(height: 18, color: border),
                _copyRow(
                  label: context.tr('fund_bank_name'),
                  value: s.bankName,
                  fieldKey: 'Bank Name',
                  titleColor: titleColor,
                  muted: muted,
                ),
                Divider(height: 18, color: border),
                _copyRow(
                  label: context.tr('fund_account_name'),
                  value: s.accountName,
                  fieldKey: 'Account Name',
                  titleColor: titleColor,
                  muted: muted,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Copy All + Live Waiting Pulse
          Row(
            children: [
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, _) => Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.successGreen.withValues(alpha: 0.4 + 0.6 * _pulseCtrl.value),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.successGreen.withValues(alpha: 0.45 * _pulseCtrl.value),
                        blurRadius: 8,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr('fund_listening_live'),
                  style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w500),
                ),
              ),
              TextButton.icon(
                onPressed: () => _copy(
                  'Details',
                  'Bank: ${s.bankName}\nAccount Number: ${s.accountNumber}\nAccount Name: ${s.accountName}\nAmount: ${s.grossAmount.toStringAsFixed(2)}',
                ),
                icon: const Icon(LucideIcons.copyCheck, size: 14),
                label: Text(context.tr('fund_copy_all'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Primary Confirm Button
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _isChecking ? null : () => _verifyNow(manual: true),
              icon: _isChecking
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                  : const Icon(LucideIcons.badgeCheck, size: 18),
              label: Text(
                _isChecking ? context.tr('fund_checking') : context.tr('fund_i_sent_it'),
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.pop(context, 'fallback_checkout'),
            child: Text(
              context.tr('fund_use_card_ussd'),
              style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _copyRow({
    required String label,
    required String value,
    required String fieldKey,
    required Color titleColor,
    required Color muted,
    bool isMono = false,
    bool isHero = false,
  }) {
    final copied = _copiedField == fieldKey;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: muted)),
              const SizedBox(height: 2),
              SelectableText(
                value,
                style: TextStyle(
                  fontSize: isHero ? 20 : 13.5,
                  fontWeight: FontWeight.w800,
                  fontFamily: isMono ? 'monospace' : null,
                  letterSpacing: isHero ? 1.4 : 0,
                  color: titleColor,
                ),
              ),
            ],
          ),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _copy(fieldKey, value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: copied
                  ? AppColors.successGreen.withValues(alpha: 0.16)
                  : AppColors.primaryForest.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  copied ? LucideIcons.check : LucideIcons.copy,
                  size: 13.5,
                  color: copied ? AppColors.successGreen : AppColors.primaryForest,
                ),
                const SizedBox(width: 4),
                Text(
                  copied ? context.tr('copied') : context.tr('copy'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: copied ? AppColors.successGreen : AppColors.primaryForest,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSuccessView(bool isDark) {
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    final muted = isDark ? Colors.white60 : AppColors.textGrey;
    final fee = _actualFee ?? widget.session.estimatedFee;
    final net = _actualNet ?? widget.session.estimatedNet;

    return Padding(
      key: const ValueKey('success'),
      padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
      child: AnimatedBuilder(
        animation: _resultCtrl,
        builder: (_, _) {
          final t = CurvedAnimation(parent: _resultCtrl, curve: Curves.elasticOut).value;
          final fade = CurvedAnimation(parent: _resultCtrl, curve: const Interval(0.15, 0.85)).value;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 112,
                height: 112,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Expanding halo ring
                    Transform.scale(
                      scale: 0.65 + (0.65 * _resultCtrl.value),
                      child: Container(
                        width: 100,
                        height: 100,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.successGreen.withValues(alpha: (1 - _resultCtrl.value) * 0.25),
                        ),
                      ),
                    ),
                    // Subtle celebratory sparkle dots
                    ...List.generate(8, (i) {
                      final angle = (i * math.pi) / 4;
                      final dist = 36 + 24 * Curves.easeOut.transform(_resultCtrl.value);
                      return Transform.translate(
                        offset: Offset(math.cos(angle) * dist, math.sin(angle) * dist),
                        child: Opacity(
                          opacity: (1 - _resultCtrl.value * 0.85).clamp(0.0, 1.0),
                          child: Container(
                            width: i.isEven ? 7 : 5,
                            height: i.isEven ? 7 : 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i.isEven ? AppColors.accentLime : AppColors.successGreen,
                            ),
                          ),
                        ),
                      );
                    }),
                    Transform.scale(
                      scale: t.clamp(0.2, 1.15),
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [AppColors.successGreen, AppColors.primaryForest],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: const Icon(LucideIcons.check, size: 40, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Opacity(
                opacity: fade,
                child: Column(
                  children: [
                    Text(
                      context.tr('fund_success_title'),
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: titleColor),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '+${CurrencyFormatter.format(net)}',
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: AppColors.successGreen,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1A2227) : const Color(0xFFF4FAF6),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.successGreen.withValues(alpha: 0.25)),
                      ),
                      child: Column(
                        children: [
                          _summaryLine(context.tr('amount_funded'), CurrencyFormatter.format(widget.session.grossAmount), titleColor, muted),
                          const SizedBox(height: 6),
                          _summaryLine(context.tr('paystack_charge'), '−${CurrencyFormatter.format(fee)}', AppColors.errorRed, muted),
                          const Divider(height: 16),
                          _summaryLine(context.tr('wallet_receive'), CurrencyFormatter.format(net), AppColors.successGreen, muted, bold: true),
                          if (_newBalance != null) ...[
                            const SizedBox(height: 6),
                            _summaryLine(context.tr('available_balance'), CurrencyFormatter.format(_newBalance!), titleColor, muted),
                          ],
                          const SizedBox(height: 6),
                          _summaryLine('Ref', widget.session.reference, muted, muted, mono: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, 'success'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(context.tr('done'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFailureView(bool isDark, {required bool expired}) {
    final color = expired ? Colors.orange : AppColors.errorRed;
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    final muted = isDark ? Colors.white60 : AppColors.textGrey;

    return Padding(
      key: ValueKey(expired ? 'expired' : 'failed'),
      padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
      child: AnimatedBuilder(
        animation: _resultCtrl,
        builder: (_, _) {
          final shake = math.sin(_resultCtrl.value * math.pi * 4) * (1 - _resultCtrl.value) * 8;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform.translate(
                offset: Offset(shake, 0),
                child: Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: 0.14),
                    border: Border.all(color: color.withValues(alpha: 0.45), width: 2),
                  ),
                  child: Icon(
                    expired ? LucideIcons.clockAlert : LucideIcons.xCircle,
                    size: 42,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                expired ? context.tr('fund_expired_title') : context.tr('fund_failed_title'),
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: titleColor),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _failureReason ?? (expired ? context.tr('fund_expired_sub') : context.tr('fund_failed_sub')),
                style: TextStyle(fontSize: 13, color: muted, height: 1.4),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context, 'regenerate'),
                  icon: const Icon(LucideIcons.refreshCw, size: 17),
                  label: Text(context.tr('fund_generate_new'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(context, 'fallback_checkout'),
                child: Text(context.tr('fund_use_card_ussd'), style: TextStyle(color: muted, fontWeight: FontWeight.w600)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, null),
                child: Text(context.tr('close'), style: TextStyle(color: muted)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _summaryLine(String label, String value, Color valColor, Color muted, {bool bold = false, bool mono = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: muted)),
        Flexible(
          child: Text(
            value,
            style: TextStyle(
              fontSize: bold ? 14 : 12,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valColor,
              fontFamily: mono ? 'monospace' : null,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
