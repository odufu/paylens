import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/chatbot/presentation/pages/chatbot_screen.dart';

/// Responsive Full-Screen Bank-Grade Receipt Page with Image Export & WhatsApp Sharing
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
  bool _isCapturing = false;

  Future<void> _handleRequery() async {
    if (widget.transaction.vendorReference == null || widget.transaction.vendorReference!.isEmpty) return;

    setState(() {
      _isRequerying = true;
    });

    try {
      final provider = Provider.of<WalletProvider>(context, listen: false);
      final res = await provider.requeryTransaction(widget.transaction.vendorReference!);

      if (mounted) {
        if (res != null) {
          final newStatus = (res['status'] as String? ?? '').toUpperCase();
          final newRemark = res['remark'] as String? ?? 'Status refreshed.';

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Transaction Status: $newStatus — $newRemark'),
              backgroundColor: newStatus == 'SUCCESS' ? AppColors.successGreen : Colors.orange,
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
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Requery failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRequerying = false;
        });
      }
    }
  }

  /// Captures the high-resolution PNG bytes of the receipt card
  Future<Uint8List?> _captureReceiptPngBytes() async {
    try {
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

  /// Shares receipt PNG image directly to WhatsApp or native OS Share Sheet
  Future<void> _shareReceiptAsImage() async {
    setState(() => _isCapturing = true);
    try {
      final pngBytes = await _captureReceiptPngBytes();
      if (pngBytes == null) {
        throw Exception('Failed to generate receipt image');
      }

      if (kIsWeb) {
        _copyFormattedReceipt();
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final filePath = '${tempDir.path}/PayLenses_Receipt_${widget.transaction.reference}.png';
      final file = File(filePath);
      await file.writeAsBytes(pngBytes);

      await Share.shareXFiles(
        [XFile(filePath)],
        text: 'PayLenses Official Transaction Receipt\nReference: ${widget.transaction.reference}',
        subject: 'PayLenses Transaction Receipt',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not share receipt image: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  /// Downloads & saves the receipt image to user storage
  Future<void> _downloadReceiptImage() async {
    setState(() => _isCapturing = true);
    try {
      final pngBytes = await _captureReceiptPngBytes();
      if (pngBytes == null) {
        throw Exception('Failed to generate receipt image');
      }

      final dir = await getApplicationDocumentsDirectory();
      final filePath = '${dir.path}/PayLenses_Receipt_${widget.transaction.reference}.png';
      final file = File(filePath);
      await file.writeAsBytes(pngBytes);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Receipt image saved: ${file.path}'),
            backgroundColor: AppColors.successGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save receipt image: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  void _copyFormattedReceipt() {
    final tx = widget.transaction;
    final isCredit = tx.amount > 0;
    final summaryText = '''
====================================
      PAY LENSES TRANSACTION RECEIPT
====================================
Title       : ${tx.title}
Sub-detail  : ${tx.subtitle}
Amount      : ${isCredit ? '+' : '-'}${CurrencyFormatter.format(tx.amount.abs())}
Status      : ${tx.status.name.toUpperCase()}
Category    : ${tx.category.name.toUpperCase()}
Reference   : ${tx.reference}
Vendor Ref  : ${tx.vendorReference ?? 'N/A'}
Gateway     : ${tx.provider}
Date & Time : ${DateFormat('MMM dd, yyyy • hh:mm:ss a').format(tx.date)}
====================================
Thank you for using Pay Lenses!
Borderless Financial Intelligence
''';

    Clipboard.setData(ClipboardData(text: summaryText));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Official transaction receipt copied to clipboard!'),
        backgroundColor: AppColors.successGreen,
      ),
    );
  }

  void _reportToCustomerCare() {
    final tx = widget.transaction;
    final reportPrompt = 'Support Request for Transaction Ref: ${tx.reference}\nTitle: ${tx.title}\nAmount: ${CurrencyFormatter.format(tx.amount.abs())}\nStatus: ${tx.status.name.toUpperCase()}';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatbotScreen(
          initialText: reportPrompt,
          transactionId: tx.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.transaction;
    final isCredit = tx.amount > 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Color statusColor = AppColors.successGreen;
    String statusText = 'SUCCESSFUL';
    if (tx.status == TransactionStatus.pending) {
      statusColor = Colors.orange;
      statusText = 'PENDING';
    } else if (tx.status == TransactionStatus.failed) {
      statusColor = AppColors.errorRed;
      statusText = 'FAILED';
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D1114) : const Color(0xFFF4F6F8),
      appBar: AppBar(
        title: const Text('Transaction Receipt', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.download, size: 20),
            tooltip: 'Download Image',
            onPressed: _isCapturing ? null : _downloadReceiptImage,
          ),
          IconButton(
            icon: const Icon(LucideIcons.share2, size: 20),
            tooltip: 'Share Receipt Image',
            onPressed: _isCapturing ? null : _shareReceiptAsImage,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                children: [
                  // Captured RepaintBoundary Component for Crisp PNG Rendering
                  RepaintBoundary(
                    key: _receiptKey,
                    child: Card(
                      elevation: 4,
                      shadowColor: Colors.black12,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      color: isDark ? const Color(0xFF141A1E) : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(28.0),
                        child: Column(
                          children: [
                            // Watermark / Brand Header
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryForest.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(LucideIcons.shieldCheck, color: AppColors.primaryForest, size: 20),
                                    ),
                                    const SizedBox(width: 10),
                                    const Text(
                                      'PAY LENSES',
                                      style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.0, fontSize: 14, color: AppColors.primaryForest),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(radius: 4, backgroundColor: statusColor),
                                      const SizedBox(width: 6),
                                      Text(
                                        statusText,
                                        style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 24),

                            // Amount Banner
                            Text(
                              isCredit ? 'Total Inflow Credited' : 'Total Outflow Charged',
                              style: const TextStyle(fontSize: 12, color: AppColors.textGrey, fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${isCredit ? '+' : '-'}${CurrencyFormatter.format(tx.amount.abs())}',
                              style: TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w900,
                                color: isCredit ? AppColors.successGreen : (isDark ? Colors.white : AppColors.textDark),
                              ),
                            ),
                            const SizedBox(height: 24),
                            Divider(color: isDark ? Colors.white12 : Colors.grey.shade200),
                            const SizedBox(height: 16),

                            // Structured Detailed Fields
                            _buildReceiptRow('Transaction Title', tx.title, isDark: isDark),
                            _buildReceiptRow('Sub-details', tx.subtitle, isDark: isDark),
                            _buildReceiptRow('Category', tx.category.name.toUpperCase(), isDark: isDark),
                            _buildReceiptRow('Reference ID', tx.reference, isDark: isDark, copyable: true),
                            if (tx.vendorReference != null && tx.vendorReference!.isNotEmpty)
                              _buildReceiptRow('Vendor Reference', tx.vendorReference!, isDark: isDark, copyable: true),
                            _buildReceiptRow('Payment Gateway', tx.provider, isDark: isDark),
                            _buildReceiptRow('Date & Time', DateFormat('MMM dd, yyyy • hh:mm:ss a').format(tx.date), isDark: isDark),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Requery Button for Pending Items
                  if (tx.status == TransactionStatus.pending && tx.vendorReference != null && tx.vendorReference!.isNotEmpty) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: _isRequerying ? null : _handleRequery,
                        icon: _isRequerying
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(LucideIcons.refreshCw, size: 18),
                        label: const Text('Requery Gateway Status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Action Buttons: Share Image, Download Image, Report Issue
                  Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _isCapturing ? null : _shareReceiptAsImage,
                              icon: const Icon(LucideIcons.share2, size: 16),
                              label: const Text('Share Image (WhatsApp)'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryForest,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isCapturing ? null : _downloadReceiptImage,
                              icon: const Icon(LucideIcons.download, size: 16),
                              label: const Text('Save Image'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _reportToCustomerCare,
                          icon: const Icon(LucideIcons.headphones, size: 16),
                          label: const Text('Report Issue to Customer Care'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.errorRed,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReceiptRow(
    String label,
    String value, {
    required bool isDark,
    bool copyable = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textGrey, fontSize: 12, fontWeight: FontWeight.w500)),
          const SizedBox(width: 16),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    value,
                    style: textThemeStyle(isDark),
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (copyable) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: value));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('$label copied!'), backgroundColor: AppColors.primaryForest),
                      );
                    },
                    child: const Icon(LucideIcons.copy, size: 14, color: AppColors.primaryForest),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  TextStyle textThemeStyle(bool isDark) {
    return TextStyle(
      fontWeight: FontWeight.bold,
      fontSize: 13,
      color: isDark ? Colors.white : AppColors.textDark,
    );
  }
}
