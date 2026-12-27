import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/features/company/data/models/organization_model.dart';

class CompanyProvider extends ChangeNotifier {
  OrganizationModel? _organization;
  bool _isLoading = false;
  bool _hasLoadedForSession = false;
  String? _loadedUserId;
  bool _preferPersonalApp = false;
  StreamSubscription<AuthState>? _authSub;

  CompanyProvider() {
    try {
      if (SupabaseService.client.auth.currentUser != null) {
        unawaited(loadMyOrganization());
      }
      _authSub = SupabaseService.client.auth.onAuthStateChange.listen((data) {
        final uid = data.session?.user.id;
        if (uid == null) {
          reset();
        } else if (uid != _loadedUserId) {
          unawaited(loadMyOrganization(userId: uid));
        }
      });
    } catch (_) {
      // Safe fallback in unit tests before Supabase initialization.
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  OrganizationModel? get organization => _organization;
  bool get hasOrganization => _organization != null;
  bool get isLoading => _isLoading;
  bool get preferPersonalApp => _preferPersonalApp;

  void setPreferPersonalApp(bool value) {
    if (_preferPersonalApp == value) return;
    _preferPersonalApp = value;
    notifyListeners();
  }

  void reset() {
    _organization = null;
    _isLoading = false;
    _hasLoadedForSession = false;
    _loadedUserId = null;
    _preferPersonalApp = false;
    notifyListeners();
  }

  /// Ensures we have queried the signed-in user's organization once per user session.
  Future<OrganizationModel?> ensureLoaded({bool force = false}) async {
    final uid = SupabaseService.client.auth.currentUser?.id;
    if (uid == null) {
      if (_organization != null || _loadedUserId != null) {
        reset();
      }
      return null;
    }
    if (!force && _hasLoadedForSession && _loadedUserId == uid) {
      return _organization;
    }
    return loadMyOrganization(userId: uid);
  }

  Future<OrganizationModel?> loadMyOrganization({String? userId}) async {
    final uid = userId ?? SupabaseService.client.auth.currentUser?.id;
    if (uid == null) {
      reset();
      return null;
    }
    _isLoading = true;
    notifyListeners();
    try {
      // First check owned organizations (primary owner path)
      final owned = await SupabaseService.client
          .from('organizations')
          .select()
          .eq('owner_id', uid)
          .order('created_at', ascending: true)
          .limit(1)
          .maybeSingle();

      if (owned != null) {
        _organization = OrganizationModel.fromJson(Map<String, dynamic>.from(owned));
      } else {
        // Also check membership table for invited team members
        final member = await SupabaseService.client
            .from('organization_members')
            .select('organization_id, organizations(*)')
            .eq('profile_id', uid)
            .limit(1)
            .maybeSingle();
        final orgMap = member?['organizations'];
        if (orgMap is Map) {
          _organization = OrganizationModel.fromJson(Map<String, dynamic>.from(orgMap));
        } else {
          _organization = null;
        }
      }
      _loadedUserId = uid;
      _hasLoadedForSession = true;
      return _organization;
    } catch (e) {
      debugPrint('Failed to load organization: $e');
      _loadedUserId = uid;
      _hasLoadedForSession = true;
      return _organization;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<OrganizationModel> registerOrganization({
    required String companyName,
    required String businessType,
    String? industry,
    String? rcNumber,
    String? tin,
    String? companyEmail,
    String? companyPhone,
    String? address,
    String? city,
    String? state,
    String staffSize = '1-10',
    String? website,
    String? contactPersonName,
    double monthlyBudgetTarget = 0.0,
  }) async {
    final res = await SupabaseService.client.rpc('register_organization', params: {
      'p_company_name': companyName.trim(),
      'p_business_type': businessType,
      'p_industry': _nullIfBlank(industry),
      'p_rc_number': _nullIfBlank(rcNumber),
      'p_tin': _nullIfBlank(tin),
      'p_company_email': _nullIfBlank(companyEmail),
      'p_company_phone': _nullIfBlank(companyPhone),
      'p_address': _nullIfBlank(address),
      'p_city': _nullIfBlank(city),
      'p_state': _nullIfBlank(state),
      'p_staff_size': staffSize,
      'p_website': _nullIfBlank(website),
      'p_contact_person_name': _nullIfBlank(contactPersonName),
      'p_monthly_budget_target': monthlyBudgetTarget,
    });

    if (res is Map && res['organization'] is Map) {
      _organization = OrganizationModel.fromJson(
        Map<String, dynamic>.from(res['organization'] as Map),
      );
      _loadedUserId = SupabaseService.client.auth.currentUser?.id;
      _hasLoadedForSession = true;
      _preferPersonalApp = false;
      notifyListeners();
      return _organization!;
    }
    throw Exception('Unable to register organization. Please try again.');
  }

  Future<OrganizationModel> updateOrganization({
    required String orgId,
    required String companyName,
    required String businessType,
    String? industry,
    String? rcNumber,
    String? tin,
    String? companyEmail,
    String? companyPhone,
    String? address,
    String? city,
    String? state,
    String staffSize = '1-10',
    String? website,
    String? contactPersonName,
    double monthlyBudgetTarget = 0.0,
  }) async {
    final row = await SupabaseService.client
        .from('organizations')
        .update({
          'company_name': companyName.trim(),
          'business_type': businessType,
          'industry': _nullIfBlank(industry),
          'rc_number': _nullIfBlank(rcNumber),
          'tin': _nullIfBlank(tin),
          'company_email': _nullIfBlank(companyEmail),
          'company_phone': _nullIfBlank(companyPhone),
          'address': _nullIfBlank(address),
          'city': _nullIfBlank(city),
          'state': _nullIfBlank(state),
          'staff_size': staffSize,
          'website': _nullIfBlank(website),
          'contact_person_name': _nullIfBlank(contactPersonName),
          'monthly_budget_target': monthlyBudgetTarget < 0 ? 0.0 : monthlyBudgetTarget,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', orgId)
        .select()
        .single();

    _organization = OrganizationModel.fromJson(Map<String, dynamic>.from(row));
    notifyListeners();
    return _organization!;
  }

  String? _nullIfBlank(String? value) {
    final cleaned = value?.trim() ?? '';
    return cleaned.isEmpty ? null : cleaned;
  }
}
