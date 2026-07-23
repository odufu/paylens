import 'package:flutter/foundation.dart';
import 'package:mspay/features/utilities/domain/repositories/i_vending_gateway.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';

/// Modular VTPass Vending Adapter implementing IVendingGateway
class VtPassVendingAdapter implements IVendingGateway {
  @override
  String get name => 'VTPass';

  @override
  Future<List<Map<String, dynamic>>?> fetchDataVariations(String provider) async {
    final cleanProvider = provider.trim().toLowerCase();

    try {
      if (cleanProvider == 'glo') {
        // Fetch both Glo Direct Data and Glo SME Data variations in parallel
        final results = await Future.wait([
          VtPassService.fetchVariations('Glo', 'Data'),
          VtPassService.fetchVariations('glo-sme-data', 'Data'),
        ]);

        final List<Map<String, dynamic>> merged = [];
        if (results[0] != null) {
          merged.addAll(results[0]!);
        }
        if (results[1] != null) {
          for (final plan in results[1]!) {
            final copy = Map<String, dynamic>.from(plan);
            if (!copy['name'].toString().toLowerCase().contains('sme')) {
              copy['name'] = 'Glo SME ${copy['name']}';
            }
            merged.add(copy);
          }
        }
        return merged.isNotEmpty ? merged : null;
      } else if (cleanProvider == '9mobile' || cleanProvider == 'etisalat') {
        return await VtPassService.fetchVariations('9mobile', 'Data');
      } else if (cleanProvider == 'smile') {
        return await VtPassService.fetchVariations('Smile', 'Data');
      } else if (cleanProvider == 'spectranet') {
        return await VtPassService.fetchVariations('Spectranet', 'Data');
      } else {
        return await VtPassService.fetchVariations(provider, 'Data');
      }
    } catch (e) {
      debugPrint('VtPassVendingAdapter fetchDataVariations Exception: $e');
      return null;
    }
  }

  @override
  Future<VtPassPurchaseResult> purchaseProduct({
    required String provider,
    required String serviceType,
    required double amount,
    required String phone,
    String? variationCode,
    String? billersCode,
  }) async {
    return await VtPassService.purchaseProduct(
      serviceType: serviceType,
      target: billersCode ?? phone,
      amount: amount,
      providerName: provider,
      variationCode: variationCode,
      phone: phone,
    );
  }

  @override
  Future<MeterValidationResult> validateMeter({
    required String disco,
    required String meterNumber,
    required String meterType,
  }) async {
    return await VtPassService.validateMeter(
      meterNumber: meterNumber,
      discoCode: disco,
    );
  }

  @override
  Future<SmartcardValidationResult> validateSmartcard({
    required String provider,
    required String smartcardNumber,
  }) async {
    return await VtPassService.validateSmartcard(
      provider: provider,
      smartcardNumber: smartcardNumber,
    );
  }
}
