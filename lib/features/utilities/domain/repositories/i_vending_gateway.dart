import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';

/// Clean Architecture Abstract Interface for Modular Vending Providers (VTPass, ClubKonnect, etc.)
abstract class IVendingGateway {
  /// Name identifier of the vending provider (e.g. 'VTPass', 'ClubKonnect')
  String get name;

  /// Fetches live data plan variations for a network provider (MTN, Airtel, Glo, 9mobile, Smile, Spectranet)
  Future<List<Map<String, dynamic>>?> fetchDataVariations(String provider);

  /// Executes a utility purchase (Airtime, Data, Electricity, Cable TV, Betting, WAEC, JAMB)
  Future<VtPassPurchaseResult> purchaseProduct({
    required String provider,
    required String serviceType,
    required double amount,
    required String phone,
    String? variationCode,
    String? billersCode,
  });

  /// Validates a customer meter number
  Future<MeterValidationResult> validateMeter({
    required String disco,
    required String meterNumber,
    required String meterType,
  });

  /// Validates a customer smartcard / IUC number
  Future<SmartcardValidationResult> validateSmartcard({
    required String provider,
    required String smartcardNumber,
  });
}
