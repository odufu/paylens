import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/branded_receipt_card.dart';
import 'package:mspay/core/services/receipt_pdf_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/receipt_export_helper.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';

class ReceiptModal extends StatefulWidget {
  final String serviceTitle;
  final String recipient;
  final double amount;
  final String transactionId;
  final String? token;
  final String providerName;
  final bool isProcessing;
  final String? statusSubtitle;
  final Future<Map<String, dynamic>?> Function()? onCheckStatus;
  final bool popParentOnDone;

  // Optional rich breakdown fields for official business receipt rendering
  final double? subtotalAmount;
  final double serviceFee;
  final double cashbackApplied;
  final double cashbackEarned;
  final String? vendorReference;
  final String? narrative;
  final String? categoryLabel;

  const ReceiptModal({
    super.key,
    required this.serviceTitle,
    required this.recipient,
    required this.amount,
    required this.transactionId,
    this.token,
    required this.providerName,
    this.isProcessing = false,
    this.statusSubtitle,
    this.onCheckStatus,
    this.popParentOnDone = true,
    this.subtotalAmount,
    this.serviceFee = 0.0,
    this.cashbackApplied = 0.0,
    this.cashbackEarned = 0.0,
    this.vendorReference,
    this.narrative,
    this.categoryLabel,
  });

  static void show(
    BuildContext context, {
    required String serviceTitle,
    required String recipient,
    required double amount,
    required String transactionId,
    String? token,
    required String providerName,
    bool isProcessing = false,
    String? statusSubtitle,
    Future<Map<String, dynamic>?> Function()? onCheckStatus,
    bool popParentOnDone = true,
    double? subtotalAmount,
    double serviceFee = 0.0,
    double cashbackApplied = 0.0,
    double cashbackEarned = 0.0,
    String? vendorReference,
    String? narrative,
    String? categoryLabel,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReceiptModal(
        serviceTitle: serviceTitle,
        recipient: recipient,
        amount: amount,
        transactionId: transactionId,
        token: token,
        providerName: providerName,
        isProcessing: isProcessing,
        statusSubtitle: statusSubtitle,
        onCheckStatus: onCheckStatus,
        popParentOnDone: popParentOnDone,
        subtotalAmount: subtotalAmount,
        serviceFee: serviceFee,
        cashbackApplied: cashbackApplied,
        cashbackEarned: cashbackEarned,
        vendorReference: vendorReference,
        narrative: narrative,
        categoryLabel: categoryLabel,
      ),
    );
  }

  @override
  State<ReceiptModal> createState() => _ReceiptModalState();
}

class _ReceiptModalState extends State<ReceiptModal> {
  final GlobalKey _receiptKey = GlobalKey();
  late bool _isProcessing;
  late String? _token;
  String? _statusMessage;
  bool _isFailed = false;
  bool _isChecking = false;
  bool _isExporting = false;
  final DateTime _issuedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _isProcessing = widget.isProcessing;
    _token = widget.token;
    _statusMessage = widget.statusSubtitle;
  }

  ReceiptData _buildReceiptData(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final wallet = Provider.of<WalletProvider>(context, listen: false);

    final status = _isFailed
        ? 'failed'
        : (_isProcessing ? 'pending' : 'success');

    return ReceiptData(
      reference: widget.transactionId,
      vendorReference: widget.vendorReference,
      title: widget.serviceTitle,
      subtitle: _statusMessage ?? '',
      serviceLabel: widget.serviceTitle,
      provider: widget.providerName,
      beneficiary: widget.recipient,
      categoryLabel: widget.categoryLabel ??
          (widget.serviceTitle.toLowerCase().contains('transfer') ? 'TRANSFERS' : 'BILLS'),
      status: status,
      isCredit: false,
      date: _issuedAt,
      accountHolderName: auth.userFullName,
      walletId: auth.userPhone,
      accountEmail: auth.userEmail,
      kycVerified: wallet.kycVerified,
      totalAmount: widget.amount,
      subtotalAmount: widget.subtotalAmount,
      serviceFee: widget.serviceFee,
      cashbackApplied: widget.cashbackApplied,
      cashbackEarned: widget.cashbackEarned,
      tokenOrPin: _token,
      narrative: widget.narrative,
      paymentChannel: widget.serviceTitle.toLowerCase().contains('transfer')
          ? 'Internal Wallet-to-Wallet'
          : 'PayLenze Wallet',
    );
  }

  Future<void> _handleCheckStatus() async {
    if (widget.onCheckStatus == null || _isChecking) return;
    setState(() => _isChecking = true);
    try {
      final res = await widget.onCheckStatus!();
      if (!mounted) return;
      final status = res?['status']?.toString().toLowerCase();
      final remark = res?['remark']?.toString();
      final newToken = res?['token']?.toString();
      if (status == 'success') {
        setState(() {
          _isProcessing = false;
          _isFailed = false;
          if (newToken != null && newToken.isNotEmpty) _token = newToken;
          _statusMessage = remark ?? context.trRead('tx_confirmed_delivered');
        });
      } else if (status == 'failed') {
        setState(() {
          _isProcessing = false;
          _isFailed = true;
          _statusMessage = remark ?? context.trRead('tx_failed_network');
        });
      } else {
        setState(() {
          _statusMessage = context.trRead('tx_still_pending');
        });
      }
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  Future<Uint8List?> _capturePng() async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _receiptKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final img = await boundary.toImage(pixelRatio: 3.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Future<void> _export({required bool asPdf, required bool share}) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final data = _buildReceiptData(context);
      final Uint8List bytes;
      final String fileName;
      final String mimeType;
      if (asPdf) {
        bytes = await ReceiptPdfService.buildPdf(data);
        fileName = '${data.safeFileBase}.pdf';
        mimeType = 'application/pdf';
      } else {
        final captured = await _capturePng();
        if (captured == null) throw Exception('Could not render receipt image.');
        bytes = captured;
        fileName = '${data.safeFileBase}.png';
        mimeType = 'image/png';
      }

      if (share) {
        final saved = await ReceiptExportHelper.shareFile(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          text: 'PayLenze ${data.documentType}\nReference: ${data.reference}\nAmount: ${CurrencyFormatter.format(data.totalAmount)}',
          subject: 'PayLenze ${data.documentType} - ${data.documentId}',
        );
        if (kIsWeb && mounted && saved != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.trRead('receipt_downloaded', {'name': saved})),
              backgroundColor: AppColors.successGreen,
            ),
          );
        }
      } else {
        final saved = await ReceiptExportHelper.saveFile(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
        );
        if (mounted && saved != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                kIsWeb
                    ? context.trRead('receipt_downloaded', {'name': saved})
                    : context.trRead('receipt_saved', {'name': saved}),
              ),
              backgroundColor: AppColors.successGreen,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryTextColor = isDark ? const Color(0xFF9CAAA1) : AppColors.textGrey;
    final Color statusColor = _isFailed
        ? AppColors.errorRed
        : (_isProcessing ? const Color(0xFFD97706) : AppColors.successGreen);
    final IconData statusIcon = _isFailed
        ? LucideIcons.xCircle
        : (_isProcessing ? LucideIcons.clock : LucideIcons.checkCircle2);
    final String heading = _isFailed
        ? context.tr('tx_failed_heading')
        : (_isProcessing ? context.tr('tx_processing_heading') : context.tr('tx_successful_heading'));
    final String subtitle = _statusMessage ??
        (_isFailed
            ? context.tr('tx_failed_sub')
            : (_isProcessing
                ? context.tr('tx_processing_sub')
                : context.tr('tx_success_sub')));

    final receiptData = _buildReceiptData(context);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 18,
        left: 16,
        right: 16,
        top: 14,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0A0F0D) : const Color(0xFFEEF2F0),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(26),
          topRight: Radius.circular(26),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 4.5,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.grey.shade400,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 14),

            // Status Header Row
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(statusIcon, color: statusColor, size: 22),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    heading,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: secondaryTextColor, fontSize: 12),
            ),
            if (_isProcessing && widget.onCheckStatus != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isChecking ? null : _handleCheckStatus,
                icon: _isChecking
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 15),
                label: Text(_isChecking ? context.tr('checking_status') : context.tr('check_status_now')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: statusColor,
                  side: BorderSide(color: statusColor.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
              ),
            ],
            const SizedBox(height: 14),

            // Branded Business Receipt Card (also captured for PNG!)
            RepaintBoundary(
              key: _receiptKey,
              child: BrandedReceiptCard(
                data: receiptData,
                showCopyButtons: true,
              ),
            ),
            const SizedBox(height: 16),

            // Real Export & Share Controls
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _isExporting ? null : () => _export(asPdf: true, share: false),
                    icon: const Icon(LucideIcons.fileText, size: 16),
                    label: Text(context.tr('download_pdf')),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryForest,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isExporting ? null : () => _export(asPdf: false, share: false),
                    icon: const Icon(LucideIcons.image, size: 16),
                    label: Text(context.tr('download_image')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? AppColors.accentLime : AppColors.primaryForest,
                      side: BorderSide(
                        color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                        width: 1.3,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isExporting ? null : () => _export(asPdf: true, share: true),
                    icon: const Icon(LucideIcons.share2, size: 15),
                    label: Text(context.tr('share_pdf')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? Colors.white : AppColors.textDark,
                      side: BorderSide(color: isDark ? Colors.white24 : Colors.grey.shade400),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isExporting ? null : () => _export(asPdf: false, share: true),
                    icon: const Icon(LucideIcons.send, size: 15),
                    label: Text(context.tr('share_image')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? Colors.white : AppColors.textDark,
                      side: BorderSide(color: isDark ? Colors.white24 : Colors.grey.shade400),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                if (widget.popParentOnDone && Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
              child: Text(
                context.tr('done_btn'),
                style: TextStyle(
                  color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
