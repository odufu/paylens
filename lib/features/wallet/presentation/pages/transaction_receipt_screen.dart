import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/branded_receipt_card.dart';
import 'package:mspay/core/services/receipt_pdf_service.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/receipt_export_helper.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/chatbot/presentation/pages/chatbot_screen.dart';
import 'package:mspay/features/wallet/data/models/budget_model.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';

/// Full-Screen Branded Business Receipt Page with real PDF & PNG download + sharing.
class TransactionReceiptScreen extends StatefulWidget {
  final TransactionModel transaction;

  const TransactionReceiptScreen({
    super.key,
    required this.transaction,
  });

  @override
  State<TransactionReceiptScreen> createState() => _TransactionReceiptScreenState();
}

class _TransactionReceiptScreenState extends State<TransactionReceiptScreen> {
  final GlobalKey _receiptKey = GlobalKey();
  bool _isRequerying = false;
  bool _isExporting = false;
  String? _exportLabel;
  late ReceiptData _receiptData;

  @override
  void initState() {
    super.initState();
    final tx = widget.transaction;
    final walletProvider = Provider.of<WalletProvider>(context, listen: false);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    BudgetModel? linkedBudget;
    if (tx.category == TransactionCategory.budget &&
        tx.vendorReference != null &&
        tx.vendorReference!.isNotEmpty) {
      for (final b in walletProvider.budgets) {
        if (b.id == tx.vendorReference) {
          linkedBudget = b;
          break;
        }
      }
    }

    _receiptData = ReceiptData.fromTransaction(
      tx,
      accountHolderName: authProvider.userFullName,
      walletId: authProvider.userPhone,
      accountEmail: authProvider.userEmail,
      kycVerified: walletProvider.kycVerified,
      linkedBudget: linkedBudget,
    );

    _loadServerBreakdown();
  }

  /// Enriches receipt with customer-safe breakdown from Supabase RPC
  /// (never exposes internal vendor costs or profit margins).
  Future<void> _loadServerBreakdown() async {
    final txId = widget.transaction.id;
    if (txId.isEmpty) return;
    try {
      final res = await SupabaseService.client.rpc(
        'get_receipt_breakdown',
        params: {'p_tx_id': txId},
      );
      if (!mounted || res is! Map || res['success'] != true) return;

      final cbApplied = (res['cashback_applied'] as num?)?.toDouble() ?? 0.0;
      final cbEarned = (res['cashback_earned'] as num?)?.toDouble() ?? 0.0;
      final gwFee = (res['gateway_fee'] as num?)?.toDouble() ?? 0.0;
      final grossDeposit = (res['gross_deposit_amount'] as num?)?.toDouble();

      setState(() {
        _receiptData = _receiptData.copyWith(
          accountHolderName: (res['account_holder_name'] as String?)?.trim().isNotEmpty == true
              ? res['account_holder_name'] as String
              : null,
          walletId: (res['wallet_id'] as String?)?.trim().isNotEmpty == true
              ? res['wallet_id'] as String
              : null,
          accountEmail: (res['email'] as String?)?.trim().isNotEmpty == true
              ? res['email'] as String
              : null,
          kycVerified: res['kyc_verified'] as bool?,
          cashbackApplied: cbApplied,
          cashbackEarned: cbEarned,
          gatewayFee: gwFee,
          subtotalAmount: grossDeposit,
        );
      });
    } catch (e) {
      debugPrint('Receipt breakdown enrichment skipped: $e');
    }
  }

  Future<void> _handleRequery() async {
    if (widget.transaction.vendorReference == null || widget.transaction.vendorReference!.isEmpty) return;

    setState(() => _isRequerying = true);
    try {
      final provider = Provider.of<WalletProvider>(context, listen: false);
      final res = await provider.requeryTransaction(widget.transaction.vendorReference!);
      if (!mounted) return;
      if (res != null) {
        final newStatus = (res['status'] as String? ?? '').toLowerCase();
        final newRemark = res['remark'] as String? ?? 'Status refreshed.';
        if (newStatus.isNotEmpty) {
          setState(() {
            _receiptData = _receiptData.copyWith(
              status: newStatus,
              tokenOrPin: ReceiptData.extractTokenOrPin(newRemark),
            );
          });
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Transaction Status: ${newStatus.toUpperCase()} — $newRemark'),
            backgroundColor: newStatus == 'success' ? AppColors.successGreen : Colors.orange,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not refresh transaction status from gateway.'),
            backgroundColor: AppColors.errorRed,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Requery failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isRequerying = false);
    }
  }

  Future<Uint8List?> _captureReceiptPngBytes() async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _receiptKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (e) {
      debugPrint('Error capturing receipt image: $e');
      return null;
    }
  }

  Future<void> _export({required bool asPdf, required bool share}) async {
    if (_isExporting) return;
    setState(() {
      _isExporting = true;
      _exportLabel = asPdf ? 'Preparing PDF...' : 'Preparing Image...';
    });

    try {
      final Uint8List bytes;
      final String fileName;
      final String mimeType;

      if (asPdf) {
        bytes = await ReceiptPdfService.buildPdf(_receiptData);
        fileName = '${_receiptData.safeFileBase}.pdf';
        mimeType = 'application/pdf';
      } else {
        final captured = await _captureReceiptPngBytes();
        if (captured == null) {
          throw Exception('Could not render receipt image.');
        }
        bytes = captured;
        fileName = '${_receiptData.safeFileBase}.png';
        mimeType = 'image/png';
      }

      if (share) {
        final saved = await ReceiptExportHelper.shareFile(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          text: 'PayLenze ${_receiptData.documentType}\nReference: ${_receiptData.reference}\nAmount: ${CurrencyFormatter.format(_receiptData.totalAmount)}',
          subject: 'PayLenze ${_receiptData.documentType} - ${_receiptData.documentId}',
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
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: AppColors.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
          _exportLabel = null;
        });
      }
    }
  }

  void _copyFormattedReceipt() {
    final text = ReceiptPdfService.buildPlainTextSummary(_receiptData);
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Official transaction receipt copied to clipboard!'),
        backgroundColor: AppColors.successGreen,
      ),
    );
  }

  void _reportToCustomerCare() {
    final tx = widget.transaction;
    final statusName = tx.status.name.toLowerCase();
    final catName = tx.category.name.toLowerCase();
    final String inferredCat = statusName == 'pending'
        ? 'pending_bill'
        : (statusName == 'failed'
            ? 'failed_debit'
            : (catName == 'wallet'
                ? 'wallet_funding'
                : (catName == 'transfers'
                    ? 'p2p_transfer'
                    : (catName == 'budget' ? 'budget_schedule' : 'missing_token'))));
    final reportPrompt =
        'Support Request for Transaction Ref: ${tx.reference}\nTitle: ${tx.title}\nAmount: ${CurrencyFormatter.format(tx.amount.abs())}\nStatus: ${tx.status.name.toUpperCase()}';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatbotScreen(
          initialText: reportPrompt,
          transactionId: tx.id,
          customTitle: '${tx.status.name.toUpperCase()} ${tx.title}',
          initialCategory: inferredCat,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tx = widget.transaction;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0A0F0D) : const Color(0xFFEEF2F0),
      appBar: AppBar(
        title: Text(
          context.tr('transaction_receipt'),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.copy, size: 19),
            tooltip: context.tr('copy_summary'),
            onPressed: _copyFormattedReceipt,
          ),
          IconButton(
            icon: const Icon(LucideIcons.fileDown, size: 20),
            tooltip: context.tr('download_pdf'),
            onPressed: _isExporting ? null : () => _export(asPdf: true, share: false),
          ),
          IconButton(
            icon: const Icon(LucideIcons.share2, size: 19),
            tooltip: context.tr('share_pdf'),
            onPressed: _isExporting ? null : () => _export(asPdf: true, share: true),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 20.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Column(
                children: [
                  RepaintBoundary(
                    key: _receiptKey,
                    child: BrandedReceiptCard(
                      data: _receiptData,
                      showCopyButtons: true,
                    ),
                  ),
                  if (_isExporting && _exportLabel != null) ...[
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryForest),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _exportLabel!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white70 : AppColors.textDark,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),

                  // Requery Button for Pending Items
                  if (_receiptData.status == 'pending' &&
                      tx.vendorReference != null &&
                      tx.vendorReference!.isNotEmpty) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: _isRequerying ? null : _handleRequery,
                        icon: _isRequerying
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(LucideIcons.refreshCw, size: 17),
                        label: Text(
                          context.tr('check_status_now'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFB45309),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Download Row: PDF & Image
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
                            padding: const EdgeInsets.symmetric(vertical: 13),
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
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Share Row: PDF & Image
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isExporting ? null : () => _export(asPdf: true, share: true),
                          icon: const Icon(LucideIcons.share2, size: 16),
                          label: Text(context.tr('share_pdf')),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark ? Colors.white : AppColors.textDark,
                            side: BorderSide(color: isDark ? Colors.white24 : Colors.grey.shade400),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isExporting ? null : () => _export(asPdf: false, share: true),
                          icon: const Icon(LucideIcons.send, size: 16),
                          label: Text(context.tr('share_image')),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark ? Colors.white : AppColors.textDark,
                            side: BorderSide(color: isDark ? Colors.white24 : Colors.grey.shade400),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Report Issue
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: TextButton.icon(
                      onPressed: _reportToCustomerCare,
                      icon: const Icon(LucideIcons.headphones, size: 16, color: AppColors.errorRed),
                      label: Text(
                        context.tr('report_issue'),
                        style: const TextStyle(color: AppColors.errorRed, fontWeight: FontWeight.w700),
                      ),
                      style: TextButton.styleFrom(
                        backgroundColor: AppColors.errorRed.withValues(alpha: isDark ? 0.12 : 0.08),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
