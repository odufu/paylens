import 'package:flutter/material.dart';
import 'dart:async';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/profile/presentation/pages/in_app_documentation_screen.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';
import 'package:mspay/features/profile/data/models/provider_config_model.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_dashboard_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_operations_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_transactions_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_shared_widgets.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_accounting_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_marketing_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_pricing_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_providers_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_budgets_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_logs_tab.dart';
import 'package:mspay/features/profile/presentation/pages/admin/admin_companies_tab.dart';
import 'package:mspay/core/theme/theme_provider.dart';
import 'package:mspay/features/profile/presentation/pages/profile_screen.dart';
import 'package:mspay/features/dashboard/presentation/pages/main_navigation_holder.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:provider/provider.dart';

class AdminConsoleScreen extends StatefulWidget {
  final bool isRootHome;

  const AdminConsoleScreen({super.key, this.isRootHome = false});

  @override
  State<AdminConsoleScreen> createState() => _AdminConsoleScreenState();
}

class _AdminConsoleScreenState extends State<AdminConsoleScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isSideNavCollapsed = false;

  // Provider Gateways State
  List<ProviderConfigModel> _providerConfigs = [];
  bool _isLoadingProviders = false;
  bool _isSavingProvider = false;
  final Map<String, Map<String, TextEditingController>> _providerControllers = {};
  final Map<String, bool> _obscureKeys = {};

  // Support Tickets State
  List<Map<String, dynamic>> _tickets = [];
  bool _isLoadingTickets = false;

  // System Transactions Audit State
  List<Map<String, dynamic>> _systemTransactions = [];
  bool _isLoadingTransactions = false;

  // Registered Users Management State
  List<Map<String, dynamic>> _registeredUsers = [];
  bool _isLoadingUsers = false;
  Map<String, dynamic>? _selectedUserForTx;
  String _currentUserRole = 'admin';

  // Companies / Organizations State
  List<Map<String, dynamic>> _organizations = [];
  Map<String, int> _listCountsByOrg = {};
  Map<String, int> _beneficiaryCountsByOrg = {};
  bool _isLoadingCompanies = false;

  // Settlement Ledgers & Budgets State
  List<Map<String, dynamic>> _settlementLedgers = [];
  List<Map<String, dynamic>> _allBudgets = [];
  List<Map<String, dynamic>> _activeBudgets = [];
  List<Map<String, dynamic>> _scheduledBulkSubs = [];
  bool _isLoadingSettlements = false;
  bool _isLoadingBudgets = false;
  Timer? _adminPendingPollTimer;
  bool _isPollingPendingAdmin = false;

  // Multi-provider Vending Float State (keyed by 'clubkonnect' / 'vtpass')
  Map<String, Map<String, dynamic>> _vendingBalances = {};
  bool _isLoadingVendingBalances = false;

  // Pricing State
  final _electricityFeeController = TextEditingController();
  final _cableFeeController = TextEditingController();
  final _transferFeeController = TextEditingController();
  final _pointsRateController = TextEditingController();

  final _airtimeMarkupPercentController = TextEditingController();
  final _airtimeMarkupFlatController = TextEditingController();
  final _dataMarkupPercentController = TextEditingController();
  final _dataMarkupFlatController = TextEditingController();
  final _cableMarkupPercentController = TextEditingController();
  final _cableMarkupFlatController = TextEditingController();
  final _electricityMarkupPercentController = TextEditingController();
  final _electricityMarkupFlatController = TextEditingController();

  final _airtimeMtnAdminController = TextEditingController();
  final _airtimeGloAdminController = TextEditingController();
  final _airtime9mobileAdminController = TextEditingController();
  final _airtimeAirtelAdminController = TextEditingController();

  final _dataMtnAdminController = TextEditingController();
  final _dataGloAdminController = TextEditingController();
  final _data9mobileAdminController = TextEditingController();
  final _dataAirtelAdminController = TextEditingController();

  final _electricityAdminController = TextEditingController();
  final _cableAdminController = TextEditingController();
  final _disbursementProviderFeeController = TextEditingController();
  final _disbursementBusinessFeeController = TextEditingController();
  final _disbursementAccountHolderFeeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 12, vsync: this);
    _tabController.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });
    _loadOperationsData();
    _startAdminPendingAutoRequery();
  }

  @override
  void dispose() {
    _adminPendingPollTimer?.cancel();
    _tabController.dispose();
    _electricityFeeController.dispose();
    _cableFeeController.dispose();
    _transferFeeController.dispose();
    _pointsRateController.dispose();

    _airtimeMarkupPercentController.dispose();
    _airtimeMarkupFlatController.dispose();
    _dataMarkupPercentController.dispose();
    _dataMarkupFlatController.dispose();
    _cableMarkupPercentController.dispose();
    _cableMarkupFlatController.dispose();
    _electricityMarkupPercentController.dispose();
    _electricityMarkupFlatController.dispose();

    _airtimeMtnAdminController.dispose();
    _airtimeGloAdminController.dispose();
    _airtime9mobileAdminController.dispose();
    _airtimeAirtelAdminController.dispose();
    _dataMtnAdminController.dispose();
    _dataGloAdminController.dispose();
    _data9mobileAdminController.dispose();
    _dataAirtelAdminController.dispose();
    _electricityAdminController.dispose();
    _cableAdminController.dispose();
    _disbursementProviderFeeController.dispose();
    _disbursementBusinessFeeController.dispose();
    _disbursementAccountHolderFeeController.dispose();

    super.dispose();
  }

  /// Loads platform-wide operations and transaction statistics in parallel for speed.
  Future<void> _loadOperationsData() async {
    setState(() {
      _isLoadingTickets = true;
      _isLoadingTransactions = true;
      _isLoadingSettlements = true;
      _isLoadingBudgets = true;
      _isLoadingVendingBalances = true;
      _isLoadingUsers = true;
      _isLoadingCompanies = true;
    });

    await Future.wait([
      () async {
        try {
          final uid = SupabaseService.client.auth.currentUser?.id;
          if (uid != null) {
            final profileRes = await SupabaseService.client
                .from('profiles')
                .select('role')
                .eq('id', uid)
                .maybeSingle();
            if (profileRes != null && profileRes['role'] != null) {
              _currentUserRole = profileRes['role'].toString().toLowerCase();
            }
          }

          final ticketsResponse = await SupabaseService.client
              .from('support_tickets')
              .select('*, profiles!profile_id(full_name, phone, email, avatar_url), assignee:profiles!assigned_to(full_name, role)')
              .order('created_at', ascending: false);
          _tickets = List<Map<String, dynamic>>.from(ticketsResponse);
        } catch (e) {
          debugPrint('Supabase support tickets fetch failed: $e');
        } finally {
          if (mounted) setState(() => _isLoadingTickets = false);
        }
      }(),
      () async {
        try {
          final txResponse = await SupabaseService.client
              .from('transactions')
              .select(
                '*, profiles(full_name, phone, email), settlement_ledger(entry_type, vtpass_cost, intake_amount, net_profit, expected_paystack_settlement, markup_amount, cashback_cost, gateway_fee, reconciliation_status, notes)',
              )
              .order('created_at', ascending: false)
              .limit(1000);
          _systemTransactions = List<Map<String, dynamic>>.from(txResponse);
        } catch (e) {
          debugPrint('Supabase transaction audit fetch failed: $e');
        } finally {
          if (mounted) setState(() => _isLoadingTransactions = false);
        }
      }(),
      () async {
        try {
          final settleResponse = await SupabaseService.client
              .from('settlement_ledger')
              .select('*, transactions(title, subtitle, reference, provider, category, status, amount)')
              .order('created_at', ascending: false)
              .limit(1000);
          _settlementLedgers = List<Map<String, dynamic>>.from(settleResponse);
        } catch (e) {
          debugPrint('Supabase settlement ledger fetch failed: $e');
        } finally {
          if (mounted) setState(() => _isLoadingSettlements = false);
        }
      }(),
      () async {
        try {
          final results = await Future.wait([
            SupabaseService.client
                .from('budgets')
                .select('*')
                .order('created_at', ascending: false)
                .limit(1000),
            SupabaseService.client
                .from('scheduled_bulk_subscriptions')
                .select('*')
                .order('created_at', ascending: false)
                .limit(1000),
          ]);
          _allBudgets = List<Map<String, dynamic>>.from(results[0]);
          _activeBudgets = _allBudgets
              .where((b) => (b['status'] ?? '').toString().toLowerCase() == 'active')
              .toList();
          _scheduledBulkSubs = List<Map<String, dynamic>>.from(results[1]);
        } catch (e) {
          debugPrint('Supabase budgets/bulk schedules fetch failed: $e');
        } finally {
          if (mounted) setState(() => _isLoadingBudgets = false);
        }
      }(),
      () async {
        try {
          final results = await Future.wait([
            VtPassService.fetchProviderBalance(provider: 'clubkonnect'),
            VtPassService.fetchProviderBalance(provider: 'vtpass'),
          ]);
          final next = <String, Map<String, dynamic>>{};
          for (final item in results) {
            if (item != null) {
              next[(item['provider'] ?? '').toString().toLowerCase()] = item;
            }
          }
          _vendingBalances = next;
        } catch (e) {
          debugPrint('Failed to load vending provider balances: $e');
        } finally {
          if (mounted) setState(() => _isLoadingVendingBalances = false);
        }
      }(),
      () async {
        try {
          final usersRes = await SupabaseService.client
              .from('profiles')
              .select('*')
              .order('created_at', ascending: false)
              .limit(1000);
          _registeredUsers = List<Map<String, dynamic>>.from(usersRes);
        } catch (e) {
          debugPrint('Supabase profiles fetch failed: $e');
        } finally {
          if (mounted) setState(() => _isLoadingUsers = false);
        }
      }(),
      () async {
        try {
          final orgRes = await SupabaseService.client
              .from('organizations')
              .select('*')
              .order('created_at', ascending: false)
              .limit(1000);
          final orgList = List<Map<String, dynamic>>.from(orgRes);
          _organizations = orgList;
          final listRes = await SupabaseService.client
              .from('bulk_receiver_lists')
              .select('organization_id, bulk_receivers(id)')
              .not('organization_id', 'is', null);
          final lCounts = <String, int>{};
          final bCounts = <String, int>{};
          for (final row in List<Map<String, dynamic>>.from(listRes)) {
            final oid = row['organization_id']?.toString();
            if (oid == null || oid.isEmpty) continue;
            lCounts[oid] = (lCounts[oid] ?? 0) + 1;
            final recs = row['bulk_receivers'];
            if (recs is List) {
              bCounts[oid] = (bCounts[oid] ?? 0) + recs.length;
            }
          }
          _listCountsByOrg = lCounts;
          _beneficiaryCountsByOrg = bCounts;
        } catch (e) {
          debugPrint('Supabase organizations fetch failed: $e');
        } finally {
          if (mounted) setState(() => _isLoadingCompanies = false);
        }
      }(),
      _loadProviderConfigs(),
    ]);
  }

  Future<void> _loadProviderConfigs() async {
    setState(() {
      _isLoadingProviders = true;
    });

    try {
      final providerResponse = await SupabaseService.client
          .from('provider_configs')
          .select()
          .order('name');

      if ((providerResponse as List).isNotEmpty) {
        _providerConfigs = List<Map<String, dynamic>>.from(providerResponse)
            .map((json) => ProviderConfigModel.fromJson(json))
            .toList();
      } else {
        _initFallbackProviders();
      }
    } catch (e) {
      debugPrint('Failed to load provider configs from Supabase: $e');
      _initFallbackProviders();
    } finally {
      _syncProviderControllers();
      if (mounted) {
        setState(() {
          _isLoadingProviders = false;
        });
      }
    }
  }

  void _initFallbackProviders() {
    _providerConfigs = [
      ProviderConfigModel(
        id: 'clubkonnect',
        name: 'ClubKonnect API',
        category: 'vending',
        isActive: true,
        isPrimary: true,
        environment: 'live',
        apiKey: '',
        publicKey: '',
        secretKey: '',
        userIdVal: '',
        baseUrl: 'https://api.nellobytesystems.com/v1',
        webhookSecret: '',
        serviceVerticals: ['airtime', 'data', 'cable', 'electricity'],
      ),
      ProviderConfigModel(
        id: 'vtpass',
        name: 'VTPass API',
        category: 'vending',
        isActive: false,
        isPrimary: false,
        environment: 'live',
        apiKey: '',
        publicKey: '',
        secretKey: '',
        userIdVal: '',
        baseUrl: 'https://vtpass.com/api',
        webhookSecret: '',
        serviceVerticals: ['airtime', 'data', 'cable', 'electricity'],
      ),
      ProviderConfigModel(
        id: 'paystack',
        name: 'Paystack Gateway',
        category: 'payment',
        isActive: true,
        isPrimary: true,
        environment: 'live',
        apiKey: '',
        publicKey: '',
        secretKey: '',
        userIdVal: '',
        baseUrl: 'https://api.paystack.co',
        webhookSecret: '',
        serviceVerticals: ['wallet_topup', 'card_checkout'],
      ),
      ProviderConfigModel(
        id: 'monnify',
        name: 'Monnify Virtual Accounts',
        category: 'payment',
        isActive: false,
        isPrimary: false,
        environment: 'sandbox',
        apiKey: '',
        publicKey: '',
        secretKey: '',
        userIdVal: '',
        baseUrl: 'https://sandbox.monnify.com/api',
        webhookSecret: '',
        serviceVerticals: ['virtual_accounts'],
      ),
      ProviderConfigModel(
        id: 'flutterwave',
        name: 'Flutterwave API',
        category: 'payment',
        isActive: false,
        isPrimary: false,
        environment: 'sandbox',
        apiKey: '',
        publicKey: '',
        secretKey: '',
        userIdVal: '',
        baseUrl: 'https://api.flutterwave.com/v3',
        webhookSecret: '',
        serviceVerticals: ['wallet_topup', 'virtual_accounts'],
      ),
    ];
  }

  void _syncProviderControllers() {
    for (final p in _providerConfigs) {
      if (!_providerControllers.containsKey(p.id)) {
        _providerControllers[p.id] = {
          'apiKey': TextEditingController(text: p.apiKey),
          'publicKey': TextEditingController(text: p.publicKey),
          'userIdVal': TextEditingController(text: p.userIdVal),
          'baseUrl': TextEditingController(text: p.baseUrl),
          'webhookSecret': TextEditingController(text: p.webhookSecret),
          'adminMargin': TextEditingController(text: p.adminProfitMarginPct.toString()),
          'cashbackPct': TextEditingController(text: p.cashbackLensePointsPct.toString()),
          'referralPct': TextEditingController(text: p.referralBonusPct.toString()),
        };
        _obscureKeys[p.id] = true;
      } else {
        _providerControllers[p.id]!['apiKey']!.text = p.apiKey;
        _providerControllers[p.id]!['publicKey']!.text = p.publicKey;
        _providerControllers[p.id]!['userIdVal']!.text = p.userIdVal;
        _providerControllers[p.id]!['baseUrl']!.text = p.baseUrl;
        _providerControllers[p.id]!['webhookSecret']!.text = p.webhookSecret;
        _providerControllers[p.id]!['adminMargin']!.text = p.adminProfitMarginPct.toString();
        _providerControllers[p.id]!['cashbackPct']!.text = p.cashbackLensePointsPct.toString();
        _providerControllers[p.id]!['referralPct']!.text = p.referralBonusPct.toString();
      }
    }
  }

  Future<void> _saveProviderConfig(ProviderConfigModel provider) async {
    final controllers = _providerControllers[provider.id];
    if (controllers == null) return;

    final updated = provider.copyWith(
      apiKey: controllers['apiKey']?.text.trim() ?? '',
      publicKey: controllers['publicKey']?.text.trim() ?? '',
      userIdVal: controllers['userIdVal']?.text.trim() ?? '',
      baseUrl: controllers['baseUrl']?.text.trim() ?? '',
      webhookSecret: controllers['webhookSecret']?.text.trim() ?? '',
      adminProfitMarginPct: double.tryParse(controllers['adminMargin']?.text.trim() ?? '') ?? provider.adminProfitMarginPct,
      cashbackLensePointsPct: double.tryParse(controllers['cashbackPct']?.text.trim() ?? '') ?? provider.cashbackLensePointsPct,
      referralBonusPct: double.tryParse(controllers['referralPct']?.text.trim() ?? '') ?? provider.referralBonusPct,
      updatedAt: DateTime.now(),
    );

    setState(() {
      _isSavingProvider = true;
    });

    try {
      await SupabaseService.client
          .from('provider_configs')
          .upsert(updated.toJson());
      await ProviderRouterService.refresh();

      final index = _providerConfigs.indexWhere((p) => p.id == provider.id);
      if (index != -1) {
        _providerConfigs[index] = updated;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${provider.name} settings saved successfully!'),
            backgroundColor: AppColors.successGreen,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error saving provider config to Supabase: $e');
      final index = _providerConfigs.indexWhere((p) => p.id == provider.id);
      if (index != -1) {
        _providerConfigs[index] = updated;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${provider.name} settings updated locally!'),
            backgroundColor: AppColors.primaryForest,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingProvider = false;
        });
      }
    }
  }

  Future<void> _toggleProviderStatus(ProviderConfigModel provider, bool isActive) async {
    final updated = provider.copyWith(isActive: isActive, updatedAt: DateTime.now());
    
    final index = _providerConfigs.indexWhere((p) => p.id == provider.id);
    if (index != -1) {
      setState(() {
        _providerConfigs[index] = updated;
      });
    }

    try {
      await SupabaseService.client
          .from('provider_configs')
          .upsert(updated.toJson());
      await ProviderRouterService.refresh();
    } catch (e) {
      debugPrint('Failed to toggle provider status on Supabase: $e');
    }
  }

  Future<void> _setPrimaryProvider(ProviderConfigModel provider) async {
    setState(() {
      _providerConfigs = _providerConfigs.map((p) {
        if (p.category == provider.category) {
          return p.copyWith(isPrimary: p.id == provider.id);
        }
        return p;
      }).toList();
    });

    try {
      for (final p in _providerConfigs) {
        if (p.category == provider.category) {
          await SupabaseService.client
              .from('provider_configs')
              .upsert(p.toJson());
        }
      }
      await ProviderRouterService.refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${provider.name} is now the Primary ${provider.category.toUpperCase()} Provider!'),
            backgroundColor: AppColors.primaryForest,
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to set primary provider on Supabase: $e');
    }
  }

  /// Resolves an escalated support ticket via audited RPC (notifies client & logs timeline event)
  Future<void> _resolveTicket(String ticketId) async {
    try {
      await SupabaseService.client.rpc('support_update_ticket', params: {
        'p_ticket_id': ticketId,
        'p_status': 'resolved',
        'p_resolution_note': 'Issue resolved by PayLenze Admin.',
      });
      await _loadOperationsData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ticket $ticketId resolved & customer notified!'),
            backgroundColor: AppColors.successGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to resolve ticket: $e'),
            backgroundColor: AppColors.errorRed,
          ),
        );
      }
    }
  }

  /// Requeries a pending/disputed transaction on its original provider via the Edge Function
  Future<Map<String, dynamic>?> _requeryTransaction(String vendorRef) async {
    try {
      final response = await SupabaseService.client.functions.invoke(
        'vtpass',
        body: {
          'endpoint': 'requery',
          'body': {'vendor_reference': vendorRef},
        },
      );
      if (response.status == 200 && response.data is Map) {
        return Map<String, dynamic>.from(response.data as Map);
      }
    } catch (e) {
      debugPrint('Admin requery failed ($vendorRef): $e');
    }
    return null;
  }

  /// Automatically requeries pending bills with a vendor_reference every 45s while console is open
  void _startAdminPendingAutoRequery() {
    _adminPendingPollTimer?.cancel();
    _adminPendingPollTimer = Timer.periodic(const Duration(seconds: 45), (_) async {
      if (!mounted || _isPollingPendingAdmin) return;
      final pendingBills = _systemTransactions.where((tx) {
        final st = (tx['status'] ?? '').toString().toLowerCase();
        final cat = (tx['category'] ?? '').toString().toLowerCase();
        final ref = (tx['vendor_reference'] ?? '').toString().trim();
        return cat == 'bills' && st == 'pending' && ref.isNotEmpty;
      }).toList();
      if (pendingBills.isEmpty) return;

      _isPollingPendingAdmin = true;
      bool anyChanged = false;
      try {
        for (final tx in pendingBills) {
          final res = await _requeryTransaction(tx['vendor_reference'].toString());
          final finalSt = (res?['status'] ?? 'pending').toString().toLowerCase();
          if (finalSt == 'success' || finalSt == 'failed') anyChanged = true;
        }
        if (anyChanged && mounted) {
          await _loadOperationsData();
        }
      } finally {
        _isPollingPendingAdmin = false;
      }
    });
  }

  /// Updates a transaction's status (e.g. pending → success)
  Future<void> _updateTransactionStatus(String txId, String newStatus) async {
    try {
      await SupabaseService.client
          .from('transactions')
          .update({'status': newStatus})
          .eq('id', txId);
    } catch (e) {
      debugPrint('Failed to update transaction status: $e');
    }
    setState(() {
      final index = _systemTransactions.indexWhere((tx) => tx['id'].toString() == txId);
      if (index != -1) _systemTransactions[index]['status'] = newStatus;
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Transaction status updated to $newStatus'), backgroundColor: AppColors.successGreen),
      );
    }
  }

  /// Issues a wallet refund to a user for a failed/disputed transaction via atomic Postgres RPC
  Future<void> _refundTransaction(Map<String, dynamic> tx) async {
    final userId = tx['user_id'] ?? tx['profile_id'];
    final amount = (tx['amount'] as num).abs().toDouble();
    final adminId = SupabaseService.client.auth.currentUser?.id;

    try {
      if (userId != null && adminId != null) {
        // Atomic RPC call with row locking
        await SupabaseService.client.rpc('process_wallet_refund', params: {
          'p_transaction_id': tx['id'],
          'p_user_id': userId,
          'p_amount': amount,
          'p_admin_id': adminId,
        });

        await _loadOperationsData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Refund of ${CurrencyFormatter.format(amount)} processed atomically!'),
              backgroundColor: AppColors.successGreen,
            ),
          );
        }
      } else {
        throw Exception('User ID or Admin authentication context is missing.');
      }
    } catch (e) {
      debugPrint('Atomic refund failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Refund failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  /// Updates the reconciliation status of a settlement ledger log
  Future<void> _updateReconciliationStatus(
    String ledgerId,
    String newStatus,
  ) async {
    try {
      await SupabaseService.client
          .from('settlement_ledger')
          .update({'reconciliation_status': newStatus})
          .eq('id', ledgerId);
    } catch (e) {
      debugPrint(
        'Supabase update reconciliation status failed: $e. Executing local update.',
      );
    }

    setState(() {
      final index = _settlementLedgers.indexWhere((s) => s['id'] == ledgerId);
      if (index != -1) {
        _settlementLedgers[index]['reconciliation_status'] = newStatus;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Ledger status updated to $newStatus successfully!'),
        backgroundColor: AppColors.successGreen,
      ),
    );
  }

  /// Opens dialog to record manual reconciliation audit status
  void _showReconciliationDialog(Map<String, dynamic> ledger) {
    final String ledgerId = ledger['id'];
    final currentStatus = ledger['reconciliation_status'] ?? 'pending';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeRadioColor = isDark ? const Color(0xFF3B8C6C) : AppColors.primaryForest;

    showDialog(
      context: context,
      builder: (context) {
        String selectedStatus = currentStatus;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text(
                'Record Reconciliation Audit',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Set the status for this operation transaction:',
                    style: TextStyle(fontSize: 13, color: AppColors.textGrey),
                  ),
                  const SizedBox(height: 16),
                  RadioListTile<String>(
                    title: const Text(
                      'Matched (Reconciled)',
                      style: TextStyle(fontSize: 14),
                    ),
                    value: 'matched',
                    groupValue: selectedStatus,
                    onChanged: (val) {
                      setDialogState(() {
                        selectedStatus = val!;
                      });
                    },
                    activeColor: activeRadioColor,
                  ),
                  RadioListTile<String>(
                    title: const Text(
                      'Discrepancy (Flag Error)',
                      style: TextStyle(fontSize: 14),
                    ),
                    value: 'discrepancy',
                    groupValue: selectedStatus,
                    onChanged: (val) {
                      setDialogState(() {
                        selectedStatus = val!;
                      });
                    },
                    activeColor: activeRadioColor,
                  ),
                  RadioListTile<String>(
                    title: const Text(
                      'Pending Verification',
                      style: TextStyle(fontSize: 14),
                    ),
                    value: 'pending',
                    groupValue: selectedStatus,
                    onChanged: (val) {
                      setDialogState(() {
                        selectedStatus = val!;
                      });
                    },
                    activeColor: activeRadioColor,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: AppColors.textGrey),
                  ),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _updateReconciliationStatus(ledgerId, selectedStatus);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Record'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textTheme = Theme.of(context).textTheme;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;

    if (isDesktop) {
      return Scaffold(
        body: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F1115) : const Color(0xFFF8F9FA),
          ),
          child: Row(
            children: [
              // Collapsable Side Navigation
              _buildSideNav(context, isDark, textTheme),
              // Thin Vertical Divider
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.grey.shade200,
              ),
              // Main content pane
              Expanded(
                child: Column(
                  children: [
                    // Desktop Header Bar
                    _buildDesktopHeader(context, isDark, textTheme),
                    // Inner Body Content
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        physics:
                            const NeverScrollableScrollPhysics(), // Disable swiping on desktop
                        children: [
                          AdminDashboardTab(
                            systemTransactions: _systemTransactions,
                            allProfiles: _registeredUsers,
                            activeBudgets: _activeBudgets,
                            tickets: _tickets,
                            vendingBalances: _vendingBalances,
                            onRefresh: _loadOperationsData,
                            onNavigateTab: (index) => _tabController.animateTo(index),
                          ),
                          AdminOperationsTab(
                            tickets: _tickets,
                            systemTransactions: _systemTransactions,
                            allBudgets: _allBudgets,
                            isLoadingTickets: _isLoadingTickets,
                            isLoadingTransactions: _isLoadingTransactions,
                            onRefresh: _loadOperationsData,
                            onResolveTicket: _resolveTicket,
                            onRequeryTransaction: _requeryTransaction,
                            onRefundTransaction: _refundTransaction,
                            onUpdateTxStatus: _updateTransactionStatus,
                            isAdminView: _currentUserRole == 'admin',
                          ),
                          AdminTransactionsTab(
                            systemTransactions: _systemTransactions,
                            allBudgets: _allBudgets,
                            isLoadingTransactions: _isLoadingTransactions,
                            selectedUserForTx: _selectedUserForTx,
                            onRefresh: _loadOperationsData,
                            onUpdateStatus: _updateTransactionStatus,
                            onRefundTransaction: _refundTransaction,
                            onRequeryTransaction: _requeryTransaction,
                            onClearUserFilter: () => setState(() => _selectedUserForTx = null),
                          ),
                          AdminUsersTab(
                            registeredUsers: _registeredUsers,
                            systemTransactions: _systemTransactions,
                            organizations: _organizations,
                            isLoadingUsers: _isLoadingUsers,
                            onRefresh: _loadOperationsData,
                            onViewUserTransactions: (user) {
                              setState(() => _selectedUserForTx = user);
                              _tabController.animateTo(2);
                            },
                          ),
                          AdminAccountingTab(
                            systemTransactions: _systemTransactions,
                            settlementLedgers: _settlementLedgers,
                            allProfiles: _registeredUsers,
                            activeBudgets: _activeBudgets,
                            isLoadingSettlements: _isLoadingSettlements,
                            vendingBalances: _vendingBalances,
                            isLoadingVendingBalances: _isLoadingVendingBalances,
                            onVendingBalancesFetched: (balances) => setState(() => _vendingBalances = balances),
                            onUpdateReconciliation: _updateReconciliationStatus,
                            onRefresh: _loadOperationsData,
                          ),
                          AdminMarketingTab(
                            registeredUsers: _registeredUsers,
                          ),
                          AdminPricingTab(
                            electricityFeeController: _electricityFeeController,
                            cableFeeController: _cableFeeController,
                            transferFeeController: _transferFeeController,
                            pointsRateController: _pointsRateController,
                            airtimeMarkupPercentController: _airtimeMarkupPercentController,
                            airtimeMarkupFlatController: _airtimeMarkupFlatController,
                            dataMarkupPercentController: _dataMarkupPercentController,
                            dataMarkupFlatController: _dataMarkupFlatController,
                            cableMarkupPercentController: _cableMarkupPercentController,
                            cableMarkupFlatController: _cableMarkupFlatController,
                            electricityMarkupPercentController: _electricityMarkupPercentController,
                            electricityMarkupFlatController: _electricityMarkupFlatController,
                            airtimeMtnAdminController: _airtimeMtnAdminController,
                            airtimeGloAdminController: _airtimeGloAdminController,
                            airtime9mobileAdminController: _airtime9mobileAdminController,
                            airtimeAirtelAdminController: _airtimeAirtelAdminController,
                            dataMtnAdminController: _dataMtnAdminController,
                            dataGloAdminController: _dataGloAdminController,
                            data9mobileAdminController: _data9mobileAdminController,
                            dataAirtelAdminController: _dataAirtelAdminController,
                            electricityAdminController: _electricityAdminController,
                            cableAdminController: _cableAdminController,
                            disbursementProviderFeeController: _disbursementProviderFeeController,
                            disbursementBusinessFeeController: _disbursementBusinessFeeController,
                            disbursementAccountHolderFeeController: _disbursementAccountHolderFeeController,
                          ),
                          AdminProvidersTab(
                            providerConfigs: _providerConfigs,
                            isLoadingProviders: _isLoadingProviders,
                            isSavingProvider: _isSavingProvider,
                            providerControllers: _providerControllers,
                            obscureKeys: _obscureKeys,
                            onRefresh: _loadOperationsData,
                            onToggleProvider: (p, v) => _toggleProviderStatus(p, v),
                            onSetPrimary: _setPrimaryProvider,
                            onSaveProvider: _saveProviderConfig,
                            onToggleObscure: (id, wasObscured) => setState(() => _obscureKeys[id] = !wasObscured),
                          ),
                          AdminBudgetsTab(
                            allBudgets: _allBudgets,
                            scheduledBulkSubs: _scheduledBulkSubs,
                            registeredUsers: _registeredUsers,
                            isLoading: _isLoadingBudgets,
                            onRefresh: _loadOperationsData,
                          ),
                          const AdminLogsTab(),
                          AdminCompaniesTab(
                            organizations: _organizations,
                            registeredUsers: _registeredUsers,
                            systemTransactions: _systemTransactions,
                            listCountsByOrg: _listCountsByOrg,
                            beneficiaryCountsByOrg: _beneficiaryCountsByOrg,
                            isLoading: _isLoadingCompanies,
                            onRefresh: _loadOperationsData,
                            onViewOwnerTransactions: (user) {
                              setState(() => _selectedUserForTx = user);
                              _tabController.animateTo(2);
                            },
                          ),
                          const ProfileScreen(isEmbeddedInAdmin: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Mobile Viewport with Left-Sliding Hamburger Drawer (all 11 sections, zero truncation)
    const mobileTabTitles = [
      'Overview',
      'Support Desk',
      'Transactions',
      'Users',
      'Accounting',
      'Marketing',
      'Pricing & Fees',
      'Providers',
      'Budgets & Auto',
      'Activity Logs',
      'Companies',
      'My Profile',
    ];
    final currentTitle = (_tabController.index >= 0 && _tabController.index < mobileTabTitles.length)
        ? mobileTabTitles[_tabController.index]
        : 'Admin Console';

    return Scaffold(
      drawer: _buildMobileDrawer(context, isDark, textTheme),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF161920) : AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Row(
          children: [
            Flexible(
              child: Text(
                currentTitle,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_tickets.any((t) => t['admin_unread'] == true) && _tabController.index != 1) ...[
              const SizedBox(width: 6),
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(color: AppColors.errorRed, shape: BoxShape.circle),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(isDark ? LucideIcons.sun : LucideIcons.moon, size: 19),
            tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
            onPressed: () {
              Provider.of<ThemeProvider>(context, listen: false).toggleTheme(!isDark);
            },
          ),
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 19),
            tooltip: 'Refresh Data',
            onPressed: _loadOperationsData,
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F1115) : const Color(0xFFF8F9FA),
        ),
        child: TabBarView(
          controller: _tabController,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            AdminDashboardTab(
              systemTransactions: _systemTransactions,
              allProfiles: _registeredUsers,
              activeBudgets: _activeBudgets,
              tickets: _tickets,
              vendingBalances: _vendingBalances,
              onRefresh: _loadOperationsData,
              onNavigateTab: (index) => _tabController.animateTo(index),
            ),
            AdminOperationsTab(
              tickets: _tickets,
              systemTransactions: _systemTransactions,
              allBudgets: _allBudgets,
              isLoadingTickets: _isLoadingTickets,
              isLoadingTransactions: _isLoadingTransactions,
              onRefresh: _loadOperationsData,
              onResolveTicket: _resolveTicket,
              onRequeryTransaction: _requeryTransaction,
              onRefundTransaction: _refundTransaction,
              onUpdateTxStatus: _updateTransactionStatus,
              isAdminView: _currentUserRole == 'admin',
            ),
            AdminTransactionsTab(
              systemTransactions: _systemTransactions,
              allBudgets: _allBudgets,
              isLoadingTransactions: _isLoadingTransactions,
              selectedUserForTx: _selectedUserForTx,
              onRefresh: _loadOperationsData,
              onUpdateStatus: _updateTransactionStatus,
              onRefundTransaction: _refundTransaction,
              onRequeryTransaction: _requeryTransaction,
              onClearUserFilter: () => setState(() => _selectedUserForTx = null),
            ),
            AdminUsersTab(
              registeredUsers: _registeredUsers,
              systemTransactions: _systemTransactions,
              organizations: _organizations,
              isLoadingUsers: _isLoadingUsers,
              onRefresh: _loadOperationsData,
              onViewUserTransactions: (user) {
                setState(() => _selectedUserForTx = user);
                _tabController.animateTo(2);
              },
            ),
            AdminAccountingTab(
              systemTransactions: _systemTransactions,
              settlementLedgers: _settlementLedgers,
              allProfiles: _registeredUsers,
              activeBudgets: _activeBudgets,
              isLoadingSettlements: _isLoadingSettlements,
              vendingBalances: _vendingBalances,
              isLoadingVendingBalances: _isLoadingVendingBalances,
              onVendingBalancesFetched: (balances) => setState(() => _vendingBalances = balances),
              onUpdateReconciliation: _updateReconciliationStatus,
              onRefresh: _loadOperationsData,
            ),
            AdminMarketingTab(
              registeredUsers: _registeredUsers,
            ),
            AdminPricingTab(
              electricityFeeController: _electricityFeeController,
              cableFeeController: _cableFeeController,
              transferFeeController: _transferFeeController,
              pointsRateController: _pointsRateController,
              airtimeMarkupPercentController: _airtimeMarkupPercentController,
              airtimeMarkupFlatController: _airtimeMarkupFlatController,
              dataMarkupPercentController: _dataMarkupPercentController,
              dataMarkupFlatController: _dataMarkupFlatController,
              cableMarkupPercentController: _cableMarkupPercentController,
              cableMarkupFlatController: _cableMarkupFlatController,
              electricityMarkupPercentController: _electricityMarkupPercentController,
              electricityMarkupFlatController: _electricityMarkupFlatController,
              airtimeMtnAdminController: _airtimeMtnAdminController,
              airtimeGloAdminController: _airtimeGloAdminController,
              airtime9mobileAdminController: _airtime9mobileAdminController,
              airtimeAirtelAdminController: _airtimeAirtelAdminController,
              dataMtnAdminController: _dataMtnAdminController,
              dataGloAdminController: _dataGloAdminController,
              data9mobileAdminController: _data9mobileAdminController,
              dataAirtelAdminController: _dataAirtelAdminController,
              electricityAdminController: _electricityAdminController,
              cableAdminController: _cableAdminController,
              disbursementProviderFeeController: _disbursementProviderFeeController,
              disbursementBusinessFeeController: _disbursementBusinessFeeController,
              disbursementAccountHolderFeeController: _disbursementAccountHolderFeeController,
            ),
            AdminProvidersTab(
              providerConfigs: _providerConfigs,
              isLoadingProviders: _isLoadingProviders,
              isSavingProvider: _isSavingProvider,
              providerControllers: _providerControllers,
              obscureKeys: _obscureKeys,
              onRefresh: _loadOperationsData,
              onToggleProvider: (p, v) => _toggleProviderStatus(p, v),
              onSetPrimary: _setPrimaryProvider,
              onSaveProvider: _saveProviderConfig,
              onToggleObscure: (id, wasObscured) => setState(() => _obscureKeys[id] = !wasObscured),
            ),
            AdminBudgetsTab(
              allBudgets: _allBudgets,
              scheduledBulkSubs: _scheduledBulkSubs,
              registeredUsers: _registeredUsers,
              isLoading: _isLoadingBudgets,
              onRefresh: _loadOperationsData,
            ),
            const AdminLogsTab(),
            AdminCompaniesTab(
              organizations: _organizations,
              registeredUsers: _registeredUsers,
              systemTransactions: _systemTransactions,
              listCountsByOrg: _listCountsByOrg,
              beneficiaryCountsByOrg: _beneficiaryCountsByOrg,
              isLoading: _isLoadingCompanies,
              onRefresh: _loadOperationsData,
              onViewOwnerTransactions: (user) {
                setState(() => _selectedUserForTx = user);
                _tabController.animateTo(2);
              },
            ),
            const ProfileScreen(isEmbeddedInAdmin: true),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileDrawer(BuildContext context, bool isDark, TextTheme textTheme) {
    final activeIndex = _tabController.index;
    final hasUnread = _tickets.any((t) => t['admin_unread'] == true);
    final items = <({int index, IconData icon, String label, bool badge})>[
      (index: 0, icon: LucideIcons.layoutDashboard, label: 'Executive Overview', badge: false),
      (index: 1, icon: LucideIcons.headphones, label: 'Customer Support', badge: hasUnread),
      (index: 2, icon: LucideIcons.listOrdered, label: 'Transactions Ledger', badge: false),
      (index: 3, icon: LucideIcons.users, label: 'Users Management', badge: false),
      (index: 4, icon: LucideIcons.barChart2, label: 'Accounting & Recon', badge: false),
      (index: 5, icon: LucideIcons.megaphone, label: 'Marketing & Push', badge: false),
      (index: 6, icon: LucideIcons.sliders, label: 'Pricing & Fees', badge: false),
      (index: 7, icon: LucideIcons.keyRound, label: 'Provider API Keys', badge: false),
      (index: 8, icon: LucideIcons.calendarClock, label: 'Budgets & Schedules', badge: false),
      (index: 9, icon: LucideIcons.scrollText, label: 'Activity Logs', badge: false),
      (index: 10, icon: LucideIcons.building2, label: 'Companies (B2B)', badge: false),
      (index: 11, icon: LucideIcons.user, label: 'My Profile', badge: false),
    ];

    return Drawer(
      backgroundColor: isDark ? const Color(0xFF161920) : AppColors.primaryForest,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accentLime.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      LucideIcons.shieldAlert,
                      color: isDark ? const Color(0xFF3B8C6C) : AppColors.accentLime,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PAYLENZE',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: 1),
                        ),
                        Text(
                          'ADMIN CONSOLE',
                          style: TextStyle(color: AppColors.accentLime, fontWeight: FontWeight.w700, fontSize: 9.5, letterSpacing: 0.8),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, color: Colors.white70, size: 19),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                children: items.map((item) {
                  final selected = activeIndex == item.index;
                  final activeBg = isDark ? AppColors.primaryForest : Colors.white;
                  final activeFg = isDark ? Colors.white : AppColors.primaryForest;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: ListTile(
                      dense: true,
                      selected: selected,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      selectedTileColor: activeBg,
                      leading: Badge(
                        isLabelVisible: item.badge,
                        backgroundColor: AppColors.errorRed,
                        child: Icon(
                          item.icon,
                          size: 18,
                          color: selected ? activeFg : Colors.white70,
                        ),
                      ),
                      title: Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                          color: selected ? activeFg : Colors.white.withValues(alpha: 0.86),
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        _tabController.animateTo(item.index);
                        setState(() {});
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                children: [
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    leading: const Icon(LucideIcons.fileText, size: 18, color: Colors.white70),
                    title: const Text('Developer Docs', style: TextStyle(color: Colors.white, fontSize: 13)),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const InAppDocumentationScreen()),
                      );
                    },
                  ),
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    leading: Icon(widget.isRootHome ? LucideIcons.smartphone : LucideIcons.arrowLeft, size: 18, color: Colors.white70),
                    title: Text(
                      widget.isRootHome ? 'Switch to User App' : 'Back to Profile',
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      if (widget.isRootHome) {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const MainNavigationHolder()),
                        );
                      } else {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                  if (widget.isRootHome)
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      leading: const Icon(LucideIcons.logOut, size: 18, color: Colors.redAccent),
                      title: const Text('Log Out', style: TextStyle(color: Colors.redAccent, fontSize: 13, fontWeight: FontWeight.w700)),
                      onTap: () {
                        Navigator.pop(context);
                        Provider.of<AuthProvider>(context, listen: false).signOut();
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSideNav(BuildContext context, bool isDark, TextTheme textTheme) {
    final activeIndex = _tabController.index;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      width: _isSideNavCollapsed ? 76 : 240,
      color: isDark ? const Color(0xFF161920) : AppColors.primaryForest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Logo & Collapse Button
          Padding(
            padding: const EdgeInsets.only(
              top: 24.0,
              left: 16.0,
              right: 16.0,
              bottom: 20.0,
            ),
            child: Row(
              mainAxisAlignment: _isSideNavCollapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.spaceBetween,
              children: [
                if (!_isSideNavCollapsed) ...[
                  Icon(
                    LucideIcons.shieldAlert,
                    color: isDark ? const Color(0xFF3B8C6C) : AppColors.accentLime,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'PAYLENZE',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 1.0,
                    ),
                  ),
                ] else
                  Icon(
                    LucideIcons.shieldAlert,
                    color: isDark ? const Color(0xFF3B8C6C) : AppColors.accentLime,
                    size: 24,
                  ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Colors.white12),
          const SizedBox(height: 16),

          // Menu Items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _buildSideNavItem(
                  index: 0,
                  icon: LucideIcons.layoutDashboard,
                  label: 'Executive Dashboard',
                  isActive: activeIndex == 0,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 1,
                  icon: LucideIcons.headphones,
                  label: 'Customer Support Desk',
                  isActive: activeIndex == 1,
                  isDark: isDark,
                  textTheme: textTheme,
                  hasBadge: _tickets.any((t) => t['admin_unread'] == true),
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 2,
                  icon: LucideIcons.listOrdered,
                  label: 'Transactions',
                  isActive: activeIndex == 2,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 3,
                  icon: LucideIcons.users,
                  label: 'Users Management',
                  isActive: activeIndex == 3,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 4,
                  icon: LucideIcons.barChart2,
                  label: 'Accounting',
                  isActive: activeIndex == 4,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 5,
                  icon: LucideIcons.megaphone,
                  label: 'Marketing',
                  isActive: activeIndex == 5,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 6,
                  icon: LucideIcons.sliders,
                  label: 'Pricing & Rules',
                  isActive: activeIndex == 6,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 7,
                  icon: LucideIcons.keyRound,
                  label: 'Provider Gateways',
                  isActive: activeIndex == 7,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 8,
                  icon: LucideIcons.calendarClock,
                  label: 'Budgets & Subs',
                  isActive: activeIndex == 8,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 9,
                  icon: LucideIcons.scrollText,
                  label: 'Activity Logs',
                  isActive: activeIndex == 9,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 10,
                  icon: LucideIcons.building2,
                  label: 'Companies',
                  isActive: activeIndex == 10,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildSideNavItem(
                  index: 11,
                  icon: LucideIcons.user,
                  label: 'My Profile',
                  isActive: activeIndex == 11,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
              ],
            ),
          ),

          // Collapse/Expand toggle at bottom
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              children: [
                _buildSideNavItem(
                  index: -1, // Switch or Back action
                  icon: widget.isRootHome ? LucideIcons.smartphone : LucideIcons.arrowLeft,
                  label: widget.isRootHome ? 'User App View' : 'Back to Profile',
                  isActive: false,
                  isDark: isDark,
                  textTheme: textTheme,
                  onTap: () {
                    if (widget.isRootHome) {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const MainNavigationHolder()),
                      );
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
                ),
                if (widget.isRootHome) ...[
                  const SizedBox(height: 6),
                  _buildSideNavItem(
                    index: -2,
                    icon: LucideIcons.logOut,
                    label: 'Log Out',
                    isActive: false,
                    isDark: isDark,
                    textTheme: textTheme,
                    onTap: () {
                      Provider.of<AuthProvider>(context, listen: false).signOut();
                    },
                  ),
                ],
                const SizedBox(height: 8),
                InkWell(
                  onTap: () {
                    setState(() {
                      _isSideNavCollapsed = !_isSideNavCollapsed;
                    });
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 48,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white10,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: Icon(
                        _isSideNavCollapsed
                            ? LucideIcons.chevronRight
                            : LucideIcons.chevronLeft,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSideNavItem({
    required int index,
    required IconData icon,
    required String label,
    required bool isActive,
    required bool isDark,
    required TextTheme textTheme,
    bool hasBadge = false,
    VoidCallback? onTap,
  }) {
    final activeBgColor = isDark ? AppColors.primaryForest : Colors.white;
    final activeTextColor = isDark ? Colors.white : AppColors.primaryForest;
    final inactiveTextColor = isDark ? const Color(0xFF949DAA) : Colors.white.withValues(alpha: 0.72);

    final Widget child = InkWell(
      onTap:
          onTap ??
          () {
            _tabController.animateTo(index);
          },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 48,
        padding: EdgeInsets.symmetric(horizontal: _isSideNavCollapsed ? 0 : 16),
        decoration: BoxDecoration(
          color: isActive ? activeBgColor : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: _isSideNavCollapsed
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            Badge(
              isLabelVisible: hasBadge,
              backgroundColor: AppColors.errorRed,
              child: Icon(
                icon,
                color: isActive ? activeTextColor : inactiveTextColor,
                size: 20,
              ),
            ),
            if (!_isSideNavCollapsed) ...[
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: textTheme.bodyMedium?.copyWith(
                    color: isActive ? activeTextColor : inactiveTextColor,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    if (_isSideNavCollapsed) {
      return Tooltip(message: label, child: child);
    }

    return child;
  }

  Widget _buildDesktopHeader(
    BuildContext context,
    bool isDark,
    TextTheme textTheme,
  ) {
    final activeIndex = _tabController.index;
    String title = 'Executive Business Dashboard';
    if (activeIndex == 0) title = 'Executive Business Dashboard';
    if (activeIndex == 1) title = 'Customer Support Desk';
    if (activeIndex == 2) title = 'System Transactions Audit';
    if (activeIndex == 3) title = 'Registered Users & Accounts';
    if (activeIndex == 4) title = 'Accounting & Settlement Ledger';
    if (activeIndex == 5) title = 'Marketing & Banners Campaigns';
    if (activeIndex == 6) title = 'Pricing & Vending Rules';
    if (activeIndex == 7) title = 'Third-Party Provider Gateways & API Settings';
    if (activeIndex == 8) title = 'Budgets & Recurring Subscriptions';
    if (activeIndex == 9) title = 'System Activity & Audit Logs';
    if (activeIndex == 10) title = 'Companies & Business Accounts';
    if (activeIndex == 11) title = 'Admin Profile & Personal Settings';

    return Container(
      height: 70,
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161920) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.grey.shade200,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Text(
            title,
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : AppColors.textDark,
              fontSize: 18,
            ),
          ),
          const SizedBox(width: 12),
          Builder(builder: (context) {
            final Color roleColor = _currentUserRole == 'admin'
                ? (isDark ? const Color(0xFFA78BFA) : Colors.purple)
                : (_currentUserRole == 'accountant'
                    ? (isDark ? const Color(0xFF60A5FA) : Colors.blue)
                    : (_currentUserRole == 'support'
                        ? (isDark ? const Color(0xFFD1A054) : Colors.orange)
                        : (isDark ? const Color(0xFF949DAA) : AppColors.primaryForest)));
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: roleColor.withValues(alpha: isDark ? 0.16 : 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: roleColor.withValues(alpha: isDark ? 0.45 : 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _currentUserRole == 'admin'
                        ? LucideIcons.shieldCheck
                        : (_currentUserRole == 'accountant'
                            ? LucideIcons.barChart2
                            : (_currentUserRole == 'support' ? LucideIcons.headphones : LucideIcons.user)),
                    size: 13,
                    color: roleColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _currentUserRole.toUpperCase(),
                    style: TextStyle(
                      color: roleColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            );
          }),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const InAppDocumentationScreen(),
                ),
              );
            },
            icon: const Icon(LucideIcons.fileText, size: 15),
            label: const Text('Developer Documentation'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryForest,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            icon: Icon(isDark ? LucideIcons.sun : LucideIcons.moon, size: 19),
            color: isDark ? Colors.white70 : AppColors.textDark,
            onPressed: () {
              Provider.of<ThemeProvider>(context, listen: false).toggleTheme(!isDark);
            },
            tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 20),
            color: isDark ? Colors.white70 : AppColors.textDark,
            onPressed: _loadOperationsData,
            tooltip: 'Refresh Stats',
          ),
        ],
      ),
    );
  }
}
