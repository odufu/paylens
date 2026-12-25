import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:mspay/core/services/supabase_service.dart';

/// Dynamic Clean Architecture Router for Third-Party Gateways (Vending & Payment)
class ProviderRouterService {
  static String _activeVendingGateway = 'ClubKonnect';
  static String _activePaymentGateway = 'Paystack';
  static String _activeVendingEnvironment = 'live';
  static String _activePaymentEnvironment = 'live';
  static bool _isVendingActive = true;
  static bool _isPaymentActive = true;
  static bool _isLoaded = false;
  static StreamSubscription? _realtimeSubscription;

  /// Loads configured primary gateways and establishes Realtime Listener on Supabase
  static Future<void> init() async {
    await refresh();
    _subscribeRealtime();
  }

  /// Refreshes active provider routing rules from public non-secret `provider_routing_status`
  static Future<void> refresh() async {
    try {
      final res = await SupabaseService.client
          .from('provider_routing_status')
          .select('id, name, category, environment, is_primary, is_active');

      if (res != null && (res as List).isNotEmpty) {
        final list = List<Map<String, dynamic>>.from(res);

        // 1. Resolve active vending providers (ClubKonnect, VTPass)
        final activeVendingList = list
            .where((p) => p['category'] == 'vending' && p['is_active'] == true)
            .toList();

        if (activeVendingList.isEmpty) {
          _isVendingActive = false;
          _activeVendingGateway = 'DISABLED';
          _activeVendingEnvironment = 'none';
        } else {
          _isVendingActive = true;
          final primaryVending = activeVendingList.firstWhere(
            (p) => p['is_primary'] == true,
            orElse: () => activeVendingList.first,
          );
          _activeVendingGateway =
              primaryVending['id'] == 'vtpass' ? 'VTPass' : 'ClubKonnect';
          _activeVendingEnvironment =
              primaryVending['environment']?.toString() ?? 'live';
        }

        // 2. Resolve active payment providers (Paystack, Monnify, Flutterwave)
        final activePaymentList = list
            .where((p) => p['category'] == 'payment' && p['is_active'] == true)
            .toList();

        if (activePaymentList.isEmpty) {
          _isPaymentActive = false;
          _activePaymentGateway = 'DISABLED';
          _activePaymentEnvironment = 'none';
        } else {
          _isPaymentActive = true;
          final primaryPayment = activePaymentList.firstWhere(
            (p) => p['is_primary'] == true,
            orElse: () => activePaymentList.first,
          );
          _activePaymentGateway = primaryPayment['id'] == 'monnify'
              ? 'Monnify'
              : (primaryPayment['id'] == 'flutterwave' ? 'Flutterwave' : 'Paystack');
          _activePaymentEnvironment =
              primaryPayment['environment']?.toString() ?? 'live';
        }

        _isLoaded = true;
        debugPrint(
          'ProviderRouterService updated: Active Vending=$_activeVendingGateway ($_activeVendingEnvironment, Enabled=$_isVendingActive), Active Payment=$_activePaymentGateway ($_activePaymentEnvironment, Enabled=$_isPaymentActive)',
        );
      }
    } catch (e) {
      debugPrint('ProviderRouterService refresh exception: $e');
    }
  }

  /// Subscribes to Supabase Realtime table changes on `provider_routing_status`
  static void _subscribeRealtime() {
    try {
      _realtimeSubscription?.cancel();
      _realtimeSubscription = SupabaseService.client
          .from('provider_routing_status')
          .stream(primaryKey: ['id'])
          .listen((data) {
            if (data.isNotEmpty) {
              refresh();
            }
          });
    } catch (e) {
      debugPrint('ProviderRouterService realtime subscription error: $e');
    }
  }

  /// Returns true if at least one vending provider (VTPass or ClubKonnect) is active
  static bool get isVendingEnabled => _isVendingActive;

  /// Returns true if at least one payment provider (Paystack, Monnify, Flutterwave) is active
  static bool get isPaymentEnabled => _isPaymentActive;

  /// Returns the current active Vending Gateway name ('ClubKonnect', 'VTPass', or 'DISABLED')
  static String get activeVendingGateway {
    if (!_isLoaded) {
      init();
    }
    return _activeVendingGateway;
  }

  /// Returns the active Vending Environment ('live' vs 'sandbox')
  static String get activeVendingEnvironment {
    if (!_isLoaded) {
      init();
    }
    return _activeVendingEnvironment;
  }

  /// Returns the current active Payment Gateway name ('Paystack', 'Monnify', 'Flutterwave', or 'DISABLED')
  static String get activePaymentGateway {
    if (!_isLoaded) {
      init();
    }
    return _activePaymentGateway;
  }

  /// Returns the active Payment Environment ('live' vs 'sandbox')
  static String get activePaymentEnvironment {
    if (!_isLoaded) {
      init();
    }
    return _activePaymentEnvironment;
  }

  /// Disposes realtime stream listeners
  static void dispose() {
    _realtimeSubscription?.cancel();
  }
}
