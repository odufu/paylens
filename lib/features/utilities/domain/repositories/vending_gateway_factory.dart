import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/features/utilities/domain/repositories/i_vending_gateway.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_vending_adapter.dart';
import 'package:mspay/features/utilities/data/datasources/clubkonnect_vending_adapter.dart';

/// Clean Architecture Factory for Modular Vending Provider Gateways
class VendingGatewayFactory {
  /// Returns the active vending gateway implementation based on Admin Console routing
  static IVendingGateway getGateway([String? overrideGateway]) {
    final gatewayName =
        overrideGateway ?? ProviderRouterService.activeVendingGateway;

    if (gatewayName == 'VTPass') {
      return VtPassVendingAdapter();
    }

    return ClubKonnectVendingAdapter();
  }
}
