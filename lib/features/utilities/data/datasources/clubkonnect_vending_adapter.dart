import 'package:flutter/foundation.dart';
import 'package:mspay/features/utilities/domain/repositories/i_vending_gateway.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';

/// Modular ClubKonnect Vending Adapter implementing IVendingGateway
class ClubKonnectVendingAdapter implements IVendingGateway {
  @override
  String get name => 'ClubKonnect';

  @override
  Future<List<Map<String, dynamic>>?> fetchDataVariations(String provider) async {
    try {
      return await VtPassService.fetchVariations(provider, 'Data');
    } catch (e) {
      debugPrint('ClubKonnectVendingAdapter fetchDataVariations Exception: $e');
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
