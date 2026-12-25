import 'package:flutter_test/flutter_test.dart';
import 'package:mspay/core/services/receipt_pdf_service.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReceiptData', () {
    test('extracts prepaid electricity token and exam e-PIN', () {
      expect(
        ReceiptData.extractTokenOrPin('Power delivered. Token: 1234-5678-9012-3456-7890'),
        '1234-5678-9012-3456-7890',
      );
      expect(
        ReceiptData.extractTokenOrPin('Purchased WAEC PIN: 987654321098'),
        '987654321098',
      );
      expect(
        ReceiptData.extractTokenOrPin('Airtime top-up successful'),
        isNull,
      );
    });

    test('computes subtotal, document ID, and document type properly', () {
      final tx = TransactionModel(
        id: 'tx-123',
        title: 'Abuja Electric Prepaid',
        subtitle: 'Token: 4455-6677-8899-0011-2233 for 01234567890',
        amount: -5050.00,
        date: DateTime(2026, 12, 25, 10, 30),
        category: TransactionCategory.bills,
        status: TransactionStatus.success,
        reference: 'PLZ-ELEC-20261225ABCD',
        provider: 'ClubKonnect',
        vendorReference: 'CK-998877',
      );
      final data = ReceiptData.fromTransaction(
        tx,
        accountHolderName: 'Joel Odufu',
        walletId: '08085040146',
        kycVerified: true,
      ).copyWith(serviceFee: 50.0, cashbackEarned: 10.0);

      expect(data.documentType, 'PAYMENT RECEIPT');
      expect(data.documentId, 'PLZ-REC-261225ABCD');
      expect(data.displaySubtotal, 5000.00);
      expect(data.tokenOrPin, '4455-6677-8899-0011-2233');
      expect(data.accountTier, 'Tier 2 (BVN Verified)');
    });
  });

  group('ReceiptPdfService', () {
    test('builds valid branded A4 PDF bytes with Naira amounts and QR code', () async {
      final data = ReceiptData(
        reference: 'PLZ-TEST-2026122501',
        vendorReference: 'CK-55443322',
        title: 'MTN 1GB Weekly (SME Data)',
        subtitle: 'Delivered to 08085040146',
        serviceLabel: 'Mobile Data',
        provider: 'ClubKonnect',
        beneficiary: '08085040146',
        categoryLabel: 'BILLS',
        status: 'success',
        isCredit: false,
        date: DateTime(2026, 12, 25, 11, 15),
        accountHolderName: 'Joel Odufu',
        walletId: '08085040146',
        kycVerified: true,
        totalAmount: 418.18,
        subtotalAmount: 412.00,
        serviceFee: 6.18,
        cashbackEarned: 1.36,
      );

      final bytes = await ReceiptPdfService.buildPdf(data);
      expect(bytes.length, greaterThan(5000));
      // Standard PDF header signature: %PDF-
      expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
    });
  });
}
