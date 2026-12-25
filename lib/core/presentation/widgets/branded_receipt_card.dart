import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/services/receipt_pdf_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';

/// Crisp, print- & share-ready official business receipt card.
/// Intentionally renders on clean white business paper with PayLenze forest-green
/// letterhead so PNG exports & WhatsApp shares always look like an official document
/// regardless of whether the user's app shell is in Dark or Light mode.
class BrandedReceiptCard extends StatelessWidget {
  final ReceiptData data;
  final bool showCopyButtons;

  const BrandedReceiptCard({
    super.key,
    required this.data,
    this.showCopyButtons = true,
  });

  static const Color _forest = AppColors.primaryForest;
  static const Color _forestDark = Color(0xFF04291B);
  static const Color _lime = AppColors.accentLime;
  static const Color _ink = Color(0xFF0F172A);
  static const Color _muted = Color(0xFF64748B);
  static const Color _border = Color(0xFFCBD5E1);
  static const Color _surface = Color(0xFFF8FAFC);

  Color _statusColor() {
    switch (data.status) {
      case 'success':
        return const Color(0xFF047857);
      case 'pending':
        return const Color(0xFFB45309);
      case 'locked':
        return const Color(0xFF1D4ED8);
      case 'failed':
        return const Color(0xFFB91C1C);
      default:
        return const Color(0xFF475569);
    }
  }

  Color _statusBg() {
    switch (data.status) {
      case 'success':
        return const Color(0xFFDCFCE7);
      case 'pending':
        return const Color(0xFFFEF3C7);
      case 'locked':
        return const Color(0xFFDBEAFE);
      case 'failed':
        return const Color(0xFFFEE2E2);
      default:
        return const Color(0xFFE2E8F0);
    }
  }

  String _statusLabel(BuildContext context) {
    switch (data.status) {
      case 'success':
        return context.tr('status_chip_success');
      case 'pending':
        return context.tr('status_chip_pending');
      case 'locked':
        return context.tr('status_chip_scheduled');
      case 'failed':
        return context.tr('status_chip_failed');
      case 'cancelled':
        return context.tr('status_chip_cancelled');
      default:
        return data.status.toUpperCase();
    }
  }

  void _copy(BuildContext context, String value, String label) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.trRead('copied_to_clipboard', {'label': label})),
        backgroundColor: _forest,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stColor = _statusColor();
    final stBg = _statusBg();
    final stLabel = _statusLabel(context);
    final issuedDate = DateFormat('dd MMM yyyy • hh:mm:ss a').format(data.date);
    final fmtTotal = '${data.isCredit ? '+' : '-'}${CurrencyFormatter.format(data.totalAmount)}';

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 4,
      shadowColor: Colors.black26,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Branded Letterhead Header
          Container(
            color: _forestDark,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PAYLENZE',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.0,
                          height: 1.1,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'EMERALD CODELINES · paylenze.com',
                        style: TextStyle(
                          color: _lime,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _lime,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        context.tr('official_receipt'),
                        style: const TextStyle(
                          color: _forestDark,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      data.documentId,
                      style: const TextStyle(
                        color: Color(0xFFA7F3D0),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Lime accent bar
          Container(height: 4, color: _lime),

          // Body
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Hero Amount + Status Stamp
                Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data.documentType,
                              style: const TextStyle(
                                color: _forest,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.7,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                fmtTotal,
                                style: const TextStyle(
                                  color: _forestDark,
                                  fontSize: 27,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.4,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              issuedDate,
                              style: const TextStyle(color: _muted, fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: stBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: stColor, width: 1.2),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: stColor, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              stLabel,
                              style: TextStyle(
                                color: stColor,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Token / e-PIN Highlight Box
                if (data.tokenOrPin != null && data.tokenOrPin!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: _forestDark,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (data.serviceLabel.toLowerCase().contains('waec') ||
                                        data.serviceLabel.toLowerCase().contains('jamb'))
                                    ? context.tr('epin_card_details')
                                    : context.tr('token_generated'),
                                style: const TextStyle(
                                  color: _lime,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                data.tokenOrPin!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (showCopyButtons)
                          IconButton(
                            onPressed: () => _copy(context, data.tokenOrPin!, 'Token / PIN'),
                            icon: const Icon(LucideIcons.copy, color: _lime, size: 18),
                            tooltip: context.tr('copy'),
                          ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // Issued To / Beneficiary Pair
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('issued_to'),
                        style: const TextStyle(
                          color: _forest,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _row(context, context.tr('account_holder'), data.accountHolderName),
                      if (data.walletId.isNotEmpty)
                        _row(context, 'Wallet ID', data.walletId),
                      _row(context, context.tr('account_tier_label'), data.accountTier),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Divider(height: 1, color: _border),
                      ),
                      _row(context, context.tr('service_type'), data.serviceLabel),
                      _row(context, context.tr('provider'), data.provider),
                      _row(context, context.tr('beneficiary'), data.beneficiary),
                      _row(context, context.tr('payment_channel'), data.paymentChannel ?? 'PayLenze Wallet'),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Financial Breakdown Table
                Text(
                  context.tr('payment_breakdown'),
                  style: const TextStyle(
                    color: _forest,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _breakdownRow(
                        data.isCredit && data.gatewayFee > 0.004
                            ? context.tr('gross_deposit')
                            : context.tr('subtotal'),
                        CurrencyFormatter.format(data.displaySubtotal),
                      ),
                      if (data.serviceFee > 0.004)
                        _breakdownRow(
                          context.tr('service_fee'),
                          CurrencyFormatter.format(data.serviceFee),
                        ),
                      if (data.gatewayFee > 0.004)
                        _breakdownRow(
                          context.tr('processing_fee'),
                          '-${CurrencyFormatter.format(data.gatewayFee)}',
                          valueColor: const Color(0xFFB91C1C),
                        ),
                      if (data.cashbackApplied > 0.004)
                        _breakdownRow(
                          context.tr('cashback_applied').replaceAll(':', '').trim(),
                          '-${CurrencyFormatter.format(data.cashbackApplied)}',
                          valueColor: const Color(0xFF047857),
                        ),
                      Container(
                        color: _forest,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              data.isCredit ? context.tr('net_amount') : context.tr('amount_paid'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              CurrencyFormatter.format(data.totalAmount),
                              style: const TextStyle(
                                color: _lime,
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (data.cashbackEarned > 0.004)
                        Container(
                          color: const Color(0xFFF0FDF4),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr('cashback_earned'),
                                style: const TextStyle(
                                  color: _forest,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '+${CurrencyFormatter.format(data.cashbackEarned)}',
                                style: const TextStyle(
                                  color: _forest,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Audit References
                _row(
                  context,
                  context.tr('ref_id'),
                  data.reference,
                  copyable: showCopyButtons,
                ),
                if (data.vendorReference != null && data.vendorReference!.isNotEmpty)
                  _row(
                    context,
                    'Vendor Ref',
                    data.vendorReference!,
                    copyable: showCopyButtons,
                  ),
                _row(context, context.tr('category'), data.categoryLabel),
                if (data.scheduleDateText != null)
                  _row(context, context.tr('schedule_date_time'), data.scheduleDateText!),
                if (data.scheduleFrequency != null)
                  _row(context, context.tr('frequency_label'), data.scheduleFrequency!),
                if (data.narrative != null && data.narrative!.isNotEmpty)
                  _row(context, 'Narration', data.narrative!),
                if (data.subtitle.isNotEmpty)
                  _row(context, 'Remark', data.subtitle),

                const SizedBox(height: 14),
                const Divider(height: 1, color: _border),
                const SizedBox(height: 10),

                // Business Verification Footer with Deterministic Barcode Seal
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('valid_without_sig'),
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 9.5,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            'support@emeraldcodelines.codes · paylenze.com',
                            style: TextStyle(
                              color: _forest,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 68,
                      height: 34,
                      child: CustomPaint(
                        painter: _VerificationBarcodePainter(seed: data.reference),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Bottom Brand Footer
          Container(
            color: _forestDark,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'PAYLENZE · Smart Utility & Wallet',
                  style: TextStyle(
                    color: Color(0xFFA7F3D0),
                    fontSize: 8.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  data.documentId,
                  style: const TextStyle(
                    color: _lime,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    bool copyable = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: const TextStyle(
                color: _muted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 11.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (copyable) ...[
                  const SizedBox(width: 5),
                  GestureDetector(
                    onTap: () => _copy(context, value, label),
                    child: const Icon(LucideIcons.copy, size: 13, color: _forest),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _breakdownRow(String label, String amount, {Color? valueColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF334155), fontSize: 11.2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amount,
            style: TextStyle(
              color: valueColor ?? _ink,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _VerificationBarcodePainter extends CustomPainter {
  final String seed;
  _VerificationBarcodePainter({required this.seed});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF04291B);
    final codes = seed.codeUnits.isEmpty ? [80, 76, 90] : seed.codeUnits;
    double x = 0;
    int i = 0;
    while (x < size.width - 2) {
      final v = (codes[i % codes.length] + i * 13) % 7;
      final w = (v % 3 == 0) ? 2.4 : 1.2;
      final h = (v % 2 == 0) ? size.height : size.height * 0.82;
      canvas.drawRect(Rect.fromLTWH(x, (size.height - h) / 2, w, h), paint);
      x += w + ((v % 2 == 0) ? 1.8 : 2.6);
      i++;
    }
  }

  @override
  bool shouldRepaint(covariant _VerificationBarcodePainter oldDelegate) =>
      oldDelegate.seed != seed;
}
