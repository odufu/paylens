import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/wallet/data/models/budget_model.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';

/// Unified, customer-safe business receipt payload shared by
/// [BrandedReceiptCard] (on-screen + PNG export) and [ReceiptPdfService] (PDF export).
/// Never holds internal vendor cost, wholesale discount, or net profit data.
class ReceiptData {
  final String? transactionId;
  final String reference;
  final String? vendorReference;
  final String title;
  final String subtitle;
  final String serviceLabel;
  final String provider;
  final String beneficiary;
  final String categoryLabel;
  final String status; // success | pending | failed | locked | cancelled
  final bool isCredit;
  final DateTime date;

  // Customer / Account Holder ("Issued To")
  final String accountHolderName;
  final String walletId;
  final String accountEmail;
  final bool kycVerified;

  // Financial Breakdown
  final double totalAmount; // Final debit/credit shown as hero
  final double? subtotalAmount; // Pre-fee/pre-cashback bill or gross deposit amount
  final double serviceFee; // Flat convenience / transfer fee
  final double gatewayFee; // Paystack processing fee on deposit
  final double cashbackApplied; // Redeemed cashback offsetting this bill
  final double cashbackEarned; // Instant cashback credited for this bill

  // Optional utility / schedule fields
  final String? tokenOrPin;
  final String? scheduleDateText;
  final String? scheduleFrequency;
  final String? narrative;
  final String? paymentChannel;

  const ReceiptData({
    this.transactionId,
    required this.reference,
    this.vendorReference,
    required this.title,
    this.subtitle = '',
    required this.serviceLabel,
    required this.provider,
    required this.beneficiary,
    required this.categoryLabel,
    required this.status,
    required this.isCredit,
    required this.date,
    this.accountHolderName = 'PayLenze Customer',
    this.walletId = '',
    this.accountEmail = '',
    this.kycVerified = false,
    required this.totalAmount,
    this.subtotalAmount,
    this.serviceFee = 0.0,
    this.gatewayFee = 0.0,
    this.cashbackApplied = 0.0,
    this.cashbackEarned = 0.0,
    this.tokenOrPin,
    this.scheduleDateText,
    this.scheduleFrequency,
    this.narrative,
    this.paymentChannel,
  });

  String get documentId {
    final clean = reference.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final short = clean.length > 10 ? clean.substring(clean.length - 10) : clean;
    return 'PLZ-REC-${short.isEmpty ? '0000' : short}';
  }

  String get documentType {
    final cat = categoryLabel.toLowerCase();
    final titleLow = title.toLowerCase();
    if (status == 'locked' || cat == 'budget' && titleLow.contains('lock')) {
      return 'BUDGET RESERVATION';
    }
    if (titleLow.contains('refund') || titleLow.contains('released') || titleLow.contains('reversal')) {
      return 'REFUND ADVICE';
    }
    if (cat == 'wallet' && isCredit) return 'DEPOSIT RECEIPT';
    if (cat == 'transfers') return isCredit ? 'TRANSFER CREDIT ADVICE' : 'TRANSFER RECEIPT';
    return 'PAYMENT RECEIPT';
  }

  String get accountTier => kycVerified ? 'Tier 2 (BVN Verified)' : 'Tier 1 (Standard)';

  String get verificationUrl => 'https://paylenze.com/receipt?ref=${Uri.encodeComponent(reference)}';

  String get safeFileBase {
    final clean = reference.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return 'PayLenze_Receipt_${clean.isEmpty ? 'document' : clean}';
  }

  double get displaySubtotal {
    if (subtotalAmount != null && subtotalAmount! > 0) return subtotalAmount!;
    if (isCredit && gatewayFee > 0) return totalAmount + gatewayFee;
    final derived = totalAmount + cashbackApplied - serviceFee;
    return derived > 0 ? derived : totalAmount;
  }

  bool get hasItemizedBreakdown =>
      serviceFee > 0.004 ||
      gatewayFee > 0.004 ||
      cashbackApplied > 0.004 ||
      cashbackEarned > 0.004 ||
      (subtotalAmount != null && (subtotalAmount! - totalAmount).abs() > 0.004);

  ReceiptData copyWith({
    String? accountHolderName,
    String? walletId,
    String? accountEmail,
    bool? kycVerified,
    double? subtotalAmount,
    double? serviceFee,
    double? gatewayFee,
    double? cashbackApplied,
    double? cashbackEarned,
    String? tokenOrPin,
    String? vendorReference,
    String? status,
  }) {
    return ReceiptData(
      transactionId: transactionId,
      reference: reference,
      vendorReference: vendorReference ?? this.vendorReference,
      title: title,
      subtitle: subtitle,
      serviceLabel: serviceLabel,
      provider: provider,
      beneficiary: beneficiary,
      categoryLabel: categoryLabel,
      status: status ?? this.status,
      isCredit: isCredit,
      date: date,
      accountHolderName: accountHolderName ?? this.accountHolderName,
      walletId: walletId ?? this.walletId,
      accountEmail: accountEmail ?? this.accountEmail,
      kycVerified: kycVerified ?? this.kycVerified,
      totalAmount: totalAmount,
      subtotalAmount: subtotalAmount ?? this.subtotalAmount,
      serviceFee: serviceFee ?? this.serviceFee,
      gatewayFee: gatewayFee ?? this.gatewayFee,
      cashbackApplied: cashbackApplied ?? this.cashbackApplied,
      cashbackEarned: cashbackEarned ?? this.cashbackEarned,
      tokenOrPin: tokenOrPin ?? this.tokenOrPin,
      scheduleDateText: scheduleDateText,
      scheduleFrequency: scheduleFrequency,
      narrative: narrative,
      paymentChannel: paymentChannel,
    );
  }

  /// Extracts electricity tokens, WAEC/JAMB e-PINs, or phone targets from provider remarks.
  static String? extractTokenOrPin(String text) {
    if (text.trim().isEmpty) return null;
    final tokenMatch = RegExp(
      r'(?:token|pin|serial|voucher)\s*[:=\-#]?\s*(\d{4}(?:[\-\s]\d{4}){2,5}|[A-Z0-9\-]{8,28})',
      caseSensitive: false,
    ).firstMatch(text);
    if (tokenMatch != null) {
      final candidate = tokenMatch.group(1)?.trim();
      if (candidate != null && candidate.length >= 8) {
        return candidate.replaceAll(RegExp(r'\s{2,}'), ' ');
      }
    }
    final digitBlock = RegExp(r'\b\d{4}[\s\-]?\d{4}[\s\-]?\d{4}[\s\-]?\d{4}(?:[\s\-]?\d{4})?\b').firstMatch(text);
    if (digitBlock != null) return digitBlock.group(0)?.trim();
    return null;
  }

  static String extractBeneficiary(TransactionModel tx) {
    final sub = tx.subtitle;
    final phoneMatch = RegExp(r'(?:to|for)\s*(\+?\d{10,14})', caseSensitive: false).firstMatch(sub);
    if (phoneMatch != null) return phoneMatch.group(1)!;
    final parenMatch = RegExp(r'\(([^)]+)\)').firstMatch(sub);
    if (parenMatch != null && parenMatch.group(1)!.trim().isNotEmpty && !parenMatch.group(1)!.toLowerCase().contains('awaiting')) {
      return parenMatch.group(1)!.trim();
    }
    return sub.isNotEmpty ? sub : tx.title;
  }

  factory ReceiptData.fromTransaction(
    TransactionModel tx, {
    String accountHolderName = 'PayLenze Customer',
    String walletId = '',
    String accountEmail = '',
    bool kycVerified = false,
    BudgetModel? linkedBudget,
  }) {
    final isCredit = tx.amount > 0;
    final total = tx.amount.abs();
    final extractedToken = extractTokenOrPin(tx.subtitle);

    String channel = 'PayLenze Wallet';
    if (tx.category == TransactionCategory.wallet && isCredit) {
      channel = tx.provider.isNotEmpty ? tx.provider : 'Paystack';
    } else if (tx.category == TransactionCategory.budget && tx.status != TransactionStatus.locked) {
      channel = 'Locked Budget Escrow';
    } else if (tx.category == TransactionCategory.transfers) {
      channel = 'Internal Wallet-to-Wallet';
    }

    String beneficiary = extractBeneficiary(tx);
    if (linkedBudget != null && linkedBudget.target != null && linkedBudget.target!.isNotEmpty) {
      final pName = (linkedBudget.providerName ?? '').trim();
      beneficiary = pName.isNotEmpty
          ? '${pName.toUpperCase()} (${linkedBudget.target})'
          : linkedBudget.target!;
    }

    return ReceiptData(
      transactionId: tx.id,
      reference: tx.reference,
      vendorReference: tx.vendorReference,
      title: tx.title,
      subtitle: tx.subtitle,
      serviceLabel: tx.title,
      provider: tx.provider.isNotEmpty ? tx.provider : 'PayLenze',
      beneficiary: beneficiary,
      categoryLabel: tx.category.name.toUpperCase(),
      status: tx.status.name.toLowerCase(),
      isCredit: isCredit,
      date: tx.date.toLocal(),
      accountHolderName: accountHolderName,
      walletId: walletId,
      accountEmail: accountEmail,
      kycVerified: kycVerified,
      totalAmount: total,
      tokenOrPin: extractedToken,
      scheduleDateText: linkedBudget != null
          ? (linkedBudget.nextRunDate != null
              ? DateFormat('dd MMM yyyy • hh:mm a').format(linkedBudget.nextRunDate!.toLocal())
              : 'Manual Reservation')
          : null,
      scheduleFrequency: linkedBudget?.frequency.replaceAll('_', ' ').toUpperCase(),
      paymentChannel: channel,
    );
  }
}

/// Pure-Dart vector A4 business receipt PDF generator (WASM, Web, Android, iOS safe).
class ReceiptPdfService {
  static pw.Font? _regularFont;
  static pw.Font? _boldFont;
  static Uint8List? _logoBytes;

  static final PdfColor _forest = PdfColor.fromHex('#004B30');
  static final PdfColor _forestDark = PdfColor.fromHex('#04291B');
  static final PdfColor _lime = PdfColor.fromHex('#B8E936');
  static final PdfColor _slate900 = PdfColor.fromHex('#0F172A');
  static final PdfColor _slate700 = PdfColor.fromHex('#334155');
  static final PdfColor _slate500 = PdfColor.fromHex('#64748B');
  static final PdfColor _border = PdfColor.fromHex('#CBD5E1');
  static final PdfColor _surface = PdfColor.fromHex('#F8FAFC');
  static final PdfColor _mintBg = PdfColor.fromHex('#F0FDF4');
  static final PdfColor _mintBorder = PdfColor.fromHex('#BBF7D0');

  static Future<void> _ensureAssets() async {
    if (_regularFont == null) {
      final regData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      _regularFont = pw.Font.ttf(regData);
    }
    if (_boldFont == null) {
      final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      _boldFont = pw.Font.ttf(boldData);
    }
    if (_logoBytes == null) {
      try {
        final logoData = await rootBundle.load('assets/images/logo.png');
        _logoBytes = logoData.buffer.asUint8List();
      } catch (e) {
        debugPrint('ReceiptPdfService logo load skipped: $e');
      }
    }
  }

  static PdfColor _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'success':
        return PdfColor.fromHex('#047857');
      case 'pending':
        return PdfColor.fromHex('#B45309');
      case 'locked':
        return PdfColor.fromHex('#1D4ED8');
      case 'failed':
        return PdfColor.fromHex('#B91C1C');
      default:
        return PdfColor.fromHex('#475569');
    }
  }

  static PdfColor _statusBg(String status) {
    switch (status.toLowerCase()) {
      case 'success':
        return PdfColor.fromHex('#DCFCE7');
      case 'pending':
        return PdfColor.fromHex('#FEF3C7');
      case 'locked':
        return PdfColor.fromHex('#DBEAFE');
      case 'failed':
        return PdfColor.fromHex('#FEE2E2');
      default:
        return PdfColor.fromHex('#E2E8F0');
    }
  }

  static String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'success':
        return 'SUCCESSFUL';
      case 'pending':
        return 'PROCESSING';
      case 'locked':
        return 'SCHEDULED';
      case 'failed':
        return 'FAILED';
      case 'cancelled':
        return 'CANCELLED';
      default:
        return status.toUpperCase();
    }
  }

  static String _fmt(double amount) => CurrencyFormatter.format(amount);

  static Future<Uint8List> buildPdf(ReceiptData data) async {
    await _ensureAssets();

    final doc = pw.Document(
      title: '${data.documentType} - ${data.reference}',
      author: 'PayLenze · EMERALD CODELINES',
      creator: 'PayLenze (paylenze.com)',
    );

    final theme = pw.ThemeData.withFont(
      base: _regularFont!,
      bold: _boldFont!,
      fontFallback: [_regularFont!],
    );

    final stColor = _statusColor(data.status);
    final stBg = _statusBg(data.status);
    final stLabel = _statusLabel(data.status);
    final issuedDate = DateFormat('dd MMM yyyy, hh:mm:ss a').format(data.date);
    final heroAmountText = '${data.isCredit ? '+' : '-'}${_fmt(data.totalAmount)}';
    final heroLabel = data.isCredit
        ? 'TOTAL AMOUNT CREDITED'
        : (data.status == 'locked' ? 'AMOUNT RESERVED IN ESCROW' : 'TOTAL AMOUNT PAID');

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        theme: theme,
        build: (pw.Context ctx) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // Top Forest Green Letterhead Band
              pw.Container(
                color: _forestDark,
                padding: const pw.EdgeInsets.fromLTRB(32, 26, 32, 22),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        if (_logoBytes != null)
                          pw.Container(
                            width: 48,
                            height: 48,
                            padding: const pw.EdgeInsets.all(6),
                            decoration: pw.BoxDecoration(
                              color: PdfColors.white,
                              borderRadius: pw.BorderRadius.circular(10),
                            ),
                            child: pw.Image(pw.MemoryImage(_logoBytes!), fit: pw.BoxFit.contain),
                          ),
                        if (_logoBytes != null) pw.SizedBox(width: 12),
                        pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'PAYLENZE',
                              style: pw.TextStyle(
                                color: PdfColors.white,
                                fontSize: 19,
                                fontWeight: pw.FontWeight.bold,
                                letterSpacing: 1.2,
                              ),
                            ),
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'EMERALD CODELINES  ·  paylenze.com',
                              style: pw.TextStyle(
                                color: _lime,
                                fontSize: 8.5,
                                fontWeight: pw.FontWeight.bold,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: pw.BoxDecoration(
                            color: _lime,
                            borderRadius: pw.BorderRadius.circular(99),
                          ),
                          child: pw.Text(
                            'OFFICIAL RECEIPT',
                            style: pw.TextStyle(
                              color: _forestDark,
                              fontSize: 7.5,
                              fontWeight: pw.FontWeight.bold,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        pw.SizedBox(height: 5),
                        pw.Text(
                          data.documentType,
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          'Doc ID: ${data.documentId}',
                          style: pw.TextStyle(color: PdfColor.fromHex('#A7F3D0'), fontSize: 8),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Accent Lime Divider
              pw.Container(height: 4, color: _lime),

              // Main Document Body
              pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.fromLTRB(32, 22, 32, 18),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      // Hero Amount & Status Banner
                      pw.Container(
                        padding: const pw.EdgeInsets.all(18),
                        decoration: pw.BoxDecoration(
                          color: _mintBg,
                          borderRadius: pw.BorderRadius.circular(10),
                          border: pw.Border.all(color: _mintBorder, width: 1),
                        ),
                        child: pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: pw.CrossAxisAlignment.center,
                          children: [
                            pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text(
                                  heroLabel,
                                  style: pw.TextStyle(
                                    color: _forest,
                                    fontSize: 7.5,
                                    fontWeight: pw.FontWeight.bold,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                pw.SizedBox(height: 4),
                                pw.Text(
                                  heroAmountText,
                                  style: pw.TextStyle(
                                    color: _forestDark,
                                    fontSize: 26,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                                pw.SizedBox(height: 3),
                                pw.Text(
                                  'Issued on $issuedDate',
                                  style: pw.TextStyle(color: _slate500, fontSize: 8.5),
                                ),
                              ],
                            ),
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: pw.BoxDecoration(
                                color: stBg,
                                borderRadius: pw.BorderRadius.circular(8),
                                border: pw.Border.all(color: stColor, width: 1.2),
                              ),
                              child: pw.Text(
                                stLabel,
                                style: pw.TextStyle(
                                  color: stColor,
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      pw.SizedBox(height: 16),

                      // Two-Column Party Information
                      pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Expanded(
                            child: _pdfInfoCard(
                              title: 'ISSUED TO (ACCOUNT HOLDER)',
                              rows: [
                                ('Full Name', data.accountHolderName),
                                if (data.walletId.isNotEmpty) ('Wallet ID', data.walletId),
                                ('Account Tier', data.accountTier),
                                if (data.accountEmail.isNotEmpty) ('Email', data.accountEmail),
                              ],
                            ),
                          ),
                          pw.SizedBox(width: 12),
                          pw.Expanded(
                            child: _pdfInfoCard(
                              title: 'SERVICE & BENEFICIARY',
                              rows: [
                                ('Service', data.serviceLabel),
                                ('Provider / Rail', data.provider),
                                ('Beneficiary', data.beneficiary),
                                ('Channel', data.paymentChannel ?? 'PayLenze Wallet'),
                              ],
                            ),
                          ),
                        ],
                      ),

                      // Optional Electricity Token / e-PIN Box
                      if (data.tokenOrPin != null && data.tokenOrPin!.isNotEmpty) ...[
                        pw.SizedBox(height: 14),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: pw.BoxDecoration(
                            color: _forestDark,
                            borderRadius: pw.BorderRadius.circular(8),
                          ),
                          child: pw.Row(
                            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                (data.serviceLabel.toLowerCase().contains('waec') ||
                                        data.serviceLabel.toLowerCase().contains('jamb'))
                                    ? 'EXAM e-PIN / SERIAL'
                                    : 'PREPAID METER TOKEN',
                                style: pw.TextStyle(
                                  color: _lime,
                                  fontSize: 8,
                                  fontWeight: pw.FontWeight.bold,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              pw.Text(
                                data.tokenOrPin!,
                                style: pw.TextStyle(
                                  color: PdfColors.white,
                                  fontSize: 13.5,
                                  fontWeight: pw.FontWeight.bold,
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      pw.SizedBox(height: 16),

                      // Financial Breakdown Table
                      pw.Text(
                        'FINANCIAL BREAKDOWN',
                        style: pw.TextStyle(
                          color: _forest,
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Container(
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: _border, width: 0.8),
                          borderRadius: pw.BorderRadius.circular(8),
                        ),
                        child: pw.Column(
                          children: [
                            // Header
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: pw.BoxDecoration(
                                color: _surface,
                                borderRadius: const pw.BorderRadius.only(
                                  topLeft: pw.Radius.circular(8),
                                  topRight: pw.Radius.circular(8),
                                ),
                              ),
                              child: pw.Row(
                                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text(
                                    'DESCRIPTION',
                                    style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _slate500),
                                  ),
                                  pw.Text(
                                    'AMOUNT (NGN)',
                                    style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _slate500),
                                  ),
                                ],
                              ),
                            ),
                            pw.Container(height: 0.8, color: _border),
                            _pdfLineItem(
                              data.isCredit && data.gatewayFee > 0 ? 'Gross Deposit Amount' : data.title,
                              _fmt(data.displaySubtotal),
                            ),
                            if (data.serviceFee > 0.004)
                              _pdfLineItem('Service / Convenience Fee', _fmt(data.serviceFee)),
                            if (data.gatewayFee > 0.004)
                              _pdfLineItem('Paystack Processing Fee (Deducted)', '-${_fmt(data.gatewayFee)}', color: PdfColor.fromHex('#B91C1C')),
                            if (data.cashbackApplied > 0.004)
                              _pdfLineItem('Cashback Balance Applied', '-${_fmt(data.cashbackApplied)}', color: PdfColor.fromHex('#047857')),
                            // Total Row
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: pw.BoxDecoration(
                                color: _forest,
                                borderRadius: data.cashbackEarned > 0.004
                                    ? pw.BorderRadius.zero
                                    : const pw.BorderRadius.only(
                                        bottomLeft: pw.Radius.circular(7),
                                        bottomRight: pw.Radius.circular(7),
                                      ),
                              ),
                              child: pw.Row(
                                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text(
                                    data.isCredit ? 'Net Amount Credited' : 'Total Amount Paid',
                                    style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold),
                                  ),
                                  pw.Text(
                                    _fmt(data.totalAmount),
                                    style: pw.TextStyle(color: _lime, fontSize: 12, fontWeight: pw.FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                            if (data.cashbackEarned > 0.004)
                              pw.Container(
                                padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                decoration: pw.BoxDecoration(
                                  color: _mintBg,
                                  borderRadius: const pw.BorderRadius.only(
                                    bottomLeft: pw.Radius.circular(7),
                                    bottomRight: pw.Radius.circular(7),
                                  ),
                                ),
                                child: pw.Row(
                                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                                  children: [
                                    pw.Text(
                                      'Instant Cashback Earned (Wallet Reward)',
                                      style: pw.TextStyle(color: _forest, fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                                    ),
                                    pw.Text(
                                      '+${_fmt(data.cashbackEarned)}',
                                      style: pw.TextStyle(color: _forest, fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),

                      pw.SizedBox(height: 16),

                      // Transaction Metadata Table
                      pw.Text(
                        'TRANSACTION AUDIT REFERENCES',
                        style: pw.TextStyle(
                          color: _forest,
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Container(
                        padding: const pw.EdgeInsets.all(12),
                        decoration: pw.BoxDecoration(
                          color: _surface,
                          borderRadius: pw.BorderRadius.circular(8),
                          border: pw.Border.all(color: _border, width: 0.8),
                        ),
                        child: pw.Column(
                          children: [
                            _pdfMetaRow('Transaction Reference', data.reference),
                            if (data.vendorReference != null && data.vendorReference!.isNotEmpty)
                              _pdfMetaRow('Provider / Gateway Ref', data.vendorReference!),
                            _pdfMetaRow('Category', data.categoryLabel),
                            if (data.scheduleDateText != null)
                              _pdfMetaRow('Scheduled Execution', data.scheduleDateText!),
                            if (data.scheduleFrequency != null)
                              _pdfMetaRow('Frequency', data.scheduleFrequency!),
                            if (data.narrative != null && data.narrative!.isNotEmpty)
                              _pdfMetaRow('Narration', data.narrative!),
                            if (data.subtitle.isNotEmpty)
                              _pdfMetaRow('Remark / Details', data.subtitle),
                          ],
                        ),
                      ),

                      pw.Spacer(),

                      // Verification Footer with REAL Scannable QR Code
                      pw.Container(height: 1, color: _border),
                      pw.SizedBox(height: 12),
                      pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Expanded(
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text(
                                  'Verification & Business Notice',
                                  style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _forestDark),
                                ),
                                pw.SizedBox(height: 3),
                                pw.Text(
                                  'This document is electronically generated by PayLenze (operated by EMERALD CODELINES) and is valid as an official payment record without a handwritten signature.',
                                  style: pw.TextStyle(fontSize: 7.5, color: _slate500, lineSpacing: 1.3),
                                ),
                                pw.SizedBox(height: 4),
                                pw.Text(
                                  'Support: support@emeraldcodelines.codes  ·  Web: https://paylenze.com',
                                  style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _forest),
                                ),
                              ],
                            ),
                          ),
                          pw.SizedBox(width: 16),
                          pw.Container(
                            padding: const pw.EdgeInsets.all(5),
                            decoration: pw.BoxDecoration(
                              border: pw.Border.all(color: _border, width: 0.8),
                              borderRadius: pw.BorderRadius.circular(6),
                              color: PdfColors.white,
                            ),
                            child: pw.BarcodeWidget(
                              barcode: pw.Barcode.qrCode(),
                              data: data.verificationUrl,
                              width: 58,
                              height: 58,
                              drawText: false,
                              color: _forestDark,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              // Bottom strip
              pw.Container(
                color: _forestDark,
                padding: const pw.EdgeInsets.symmetric(horizontal: 32, vertical: 8),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'PAYLENZE  ·  Smart Bills, Data, Budgeting & Bulk Subscriptions',
                      style: pw.TextStyle(color: PdfColor.fromHex('#A7F3D0'), fontSize: 7),
                    ),
                    pw.Text(
                      data.documentId,
                      style: pw.TextStyle(color: _lime, fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _pdfInfoCard({
    required String title,
    required List<(String, String)> rows,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(11),
      decoration: pw.BoxDecoration(
        color: _surface,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _border, width: 0.8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              color: _forest,
              fontSize: 7,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 0.7,
            ),
          ),
          pw.SizedBox(height: 6),
          ...rows.map(
            (r) => pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3.5),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(r.$1, style: pw.TextStyle(color: _slate500, fontSize: 6.8)),
                  pw.Text(r.$2, style: pw.TextStyle(color: _slate900, fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _pdfLineItem(String label, String amount, {PdfColor? color}) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 7.5),
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 0.6)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Text(label, style: pw.TextStyle(fontSize: 8.8, color: _slate700)),
          ),
          pw.SizedBox(width: 12),
          pw.Text(
            amount,
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: color ?? _slate900,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _pdfMetaRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.SizedBox(
            width: 130,
            child: pw.Text(label, style: pw.TextStyle(fontSize: 7.8, color: _slate500)),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold, color: _slate900),
            ),
          ),
        ],
      ),
    );
  }

  static String buildPlainTextSummary(ReceiptData data) {
    final buf = StringBuffer()
      ..writeln('====================================')
      ..writeln('  PAYLENZE — ${data.documentType}')
      ..writeln('  EMERALD CODELINES (paylenze.com)')
      ..writeln('====================================')
      ..writeln('Document ID : ${data.documentId}')
      ..writeln('Status      : ${_statusLabel(data.status)}')
      ..writeln('Issued To   : ${data.accountHolderName}${data.walletId.isNotEmpty ? ' (${data.walletId})' : ''}')
      ..writeln('Service     : ${data.serviceLabel}')
      ..writeln('Provider    : ${data.provider}')
      ..writeln('Beneficiary : ${data.beneficiary}')
      ..writeln('Date & Time : ${DateFormat('dd MMM yyyy, hh:mm:ss a').format(data.date)}');
    if (data.tokenOrPin != null && data.tokenOrPin!.isNotEmpty) {
      buf.writeln('Token / PIN : ${data.tokenOrPin}');
    }
    buf.writeln('------------------------------------');
    buf.writeln('Subtotal    : ${_fmt(data.displaySubtotal)}');
    if (data.serviceFee > 0.004) buf.writeln('Service Fee : ${_fmt(data.serviceFee)}');
    if (data.gatewayFee > 0.004) buf.writeln('Paystack Fee: -${_fmt(data.gatewayFee)}');
    if (data.cashbackApplied > 0.004) buf.writeln('Cashback Used: -${_fmt(data.cashbackApplied)}');
    buf.writeln('TOTAL ${data.isCredit ? 'CREDITED' : 'PAID '} : ${data.isCredit ? '+' : '-'}${_fmt(data.totalAmount)}');
    if (data.cashbackEarned > 0.004) buf.writeln('Cashback Earned: +${_fmt(data.cashbackEarned)}');
    buf.writeln('------------------------------------');
    buf.writeln('Reference   : ${data.reference}');
    if (data.vendorReference != null && data.vendorReference!.isNotEmpty) {
      buf.writeln('Vendor Ref  : ${data.vendorReference}');
    }
    buf.writeln('Verify      : ${data.verificationUrl}');
    buf.writeln('====================================');
    buf.writeln('Electronically generated · valid without signature');
    return buf.toString();
  }
}
