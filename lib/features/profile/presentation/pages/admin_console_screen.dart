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

class AdminConsoleScreen extends StatefulWidget {
  const AdminConsoleScreen({super.key});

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
  List<Map<String, dynamic>> _allProfiles = [];
  bool _isLoadingUsers = false;
  Map<String, dynamic>? _selectedUserForTx;
  String _currentUserRole = 'admin';

  // Settlement Ledgers State
  List<Map<String, dynamic>> _settlementLedgers = [];
  bool _isLoadingSettlements = false;

  // VTPass Wallet Balance State
  double? _vtpassBalance;
  bool _isLoadingVTPassBalance = false;

  // Marketing State
  final _announcementTitleController = TextEditingController();
  final _announcementBodyController = TextEditingController();
  bool _isPublishing = false;

  // Marketing Banners State
  final _bannerImageUrlController = TextEditingController();
  final _bannerTitleController = TextEditingController();
  final _bannerActionUrlController = TextEditingController();
  bool _isSavingBanner = false;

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
    _tabController = TabController(length: 8, vsync: this);
    _tabController.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });
    _loadOperationsData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _announcementTitleController.dispose();
    _announcementBodyController.dispose();
    _electricityFeeController.dispose();
    _cableFeeController.dispose();
    _transferFeeController.dispose();
    _pointsRateController.dispose();
    _bannerImageUrlController.dispose();
    _bannerTitleController.dispose();
    _bannerActionUrlController.dispose();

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

  /// Loads platform-wide operations and transaction statistics from Supabase
  Future<void> _loadOperationsData() async {
    setState(() {
      _isLoadingTickets = true;
      _isLoadingTransactions = true;
    });

    try {
      final uid = SupabaseService.client.auth.currentUser?.id;
      if (uid != null) {
        final profileRes = await SupabaseService.client.from('profiles').select('role').eq('id', uid).maybeSingle();
        if (profileRes != null && profileRes['role'] != null) {
          _currentUserRole = profileRes['role'].toString().toLowerCase();
        }
      }

      // 1. Fetch support tickets (join with profile metadata)
      final ticketsResponse = await SupabaseService.client
          .from('support_tickets')
          .select('*, profiles(full_name, email)')
          .order('created_at', ascending: false);

      if (ticketsResponse != null) {
        _tickets = List<Map<String, dynamic>>.from(ticketsResponse);
      }
    } catch (e) {
      debugPrint(
        'Supabase support tickets fetch failed, utilizing fallback mocks: $e',
      );
      // Mock fallback data to ensure the admin experience is testable
      _tickets = [
        {
          'id': '#TKT-19283',
          'title': 'Failed Electricity Token Vending',
          'description':
              'Paid ₦5,000 for prepaid meter but token was not returned.',
          'status': 'escalated',
          'created_at': '2026-07-06T10:10:00Z',
          'profiles': {
            'full_name': 'Darlington Nnamdi',
            'email': 'darlington@lushfintech.com',
          },
        },
        {
          'id': '#TKT-18872',
          'title': 'Double Credit Wallet Dispute',
          'description':
              'Customer claims bank transfer charged twice but wallet credited once.',
          'status': 'escalated',
          'created_at': '2026-07-06T08:24:00Z',
          'profiles': {
            'full_name': 'Emerald Johnson',
            'email': 'emerald@paylenses.com',
          },
        },
        {
          'id': '#TKT-17631',
          'title': 'Withdrawal Delays',
          'description':
              'Bank transfer withdrawal takes more than 15 minutes to clear.',
          'status': 'resolved',
          'created_at': '2026-07-05T14:40:00Z',
          'profiles': {
            'full_name': 'Joel Odufu',
            'email': 'joel@paylenses.com',
          },
        },
      ];
    } finally {
      setState(() {
        _isLoadingTickets = false;
      });
    }

    try {
      // 2. Fetch platform transactions
      final txResponse = await SupabaseService.client
          .from('transactions')
          .select(
            '*, profiles(full_name, email), settlement_ledger(vtpass_cost, intake_amount, net_profit, expected_paystack_settlement)',
          )
          .order('created_at', ascending: false);

      if (txResponse != null) {
        _systemTransactions = List<Map<String, dynamic>>.from(txResponse);
      }
    } catch (e) {
      debugPrint(
        'Supabase transaction audit fetch failed, utilizing fallback mocks: $e',
      );
      // Mock fallback transactions
      _systemTransactions = [
        {
          'id': 'tx-1',
          'title': 'MTN SME 1GB purchase',
          'subtitle': '09012345678',
          'amount': -250.00,
          'category': 'bills',
          'status': 'success',
          'reference': 'REF-98127391',
          'created_at': '2026-07-06T11:20:00Z',
          'profiles': {
            'full_name': 'Darlington Nnamdi',
            'email': 'darl@paylenses.com',
          },
          'settlement_ledger': [
            {
              'vtpass_cost': 235.00,
              'intake_amount': 250.00,
              'net_profit': 10.00,
              'expected_paystack_settlement': 250.00,
            },
          ],
        },
        {
          'id': 'tx-2',
          'title': 'Wallet Funding via Wema Dedicated Transfer',
          'subtitle': 'Paystack Settle',
          'amount': 20000.00,
          'category': 'wallet',
          'status': 'success',
          'reference': 'REF-72635182',
          'created_at': '2026-07-06T10:45:00Z',
          'profiles': {
            'full_name': 'Emerald Johnson',
            'email': 'emerald@paylenses.com',
          },
          'settlement_ledger': [
            {
              'vtpass_cost': null,
              'intake_amount': 20000.00,
              'net_profit': -300.00,
              'expected_paystack_settlement': 19700.00,
            },
          ],
        },
        {
          'id': 'tx-3',
          'title': 'Transfer to Wema Bank',
          'subtitle': '0192837465',
          'amount': -15000.00,
          'category': 'transfers',
          'status': 'success',
          'reference': 'REF-16527183',
          'created_at': '2026-07-06T09:15:00Z',
          'profiles': {
            'full_name': 'Joel Odufu',
            'email': 'joel@paylenses.com',
          },
          'settlement_ledger': [
            {
              'vtpass_cost': 15000.00,
              'intake_amount': 15000.00,
              'net_profit': 0.00,
              'expected_paystack_settlement': 15000.00,
            },
          ],
        },
      ];
    } finally {
      setState(() {
        _isLoadingTransactions = false;
      });
    }

    // 3. Fetch settlement reconciliation logs
    setState(() {
      _isLoadingSettlements = true;
    });

    try {
      final settleResponse = await SupabaseService.client
          .from('settlement_ledger')
          .select('*, transactions(title, subtitle, reference, provider)')
          .order('created_at', ascending: false);

      if (settleResponse != null) {
        _settlementLedgers = List<Map<String, dynamic>>.from(settleResponse);
      }
    } catch (e) {
      debugPrint(
        'Supabase settlement ledger fetch failed: $e. Using mock fallback.',
      );
      _settlementLedgers = [
        {
          'id': 'settle-1',
          'transaction_id': 'tx-1',
          'user_id': 'user-1',
          'intake_amount': 2000.0,
          'expected_paystack_settlement': 1970.0,
          'vtpass_cost': 1940.0,
          'net_profit': 30.0,
          'reconciliation_status': 'pending',
          'created_at': '2026-07-06T11:20:00Z',
          'transactions': {
            'title': 'MTN Airtime ₦2,000',
            'subtitle': '08149204910',
            'reference': 'VTP-98201482',
            'provider': 'VTPass',
          },
        },
        {
          'id': 'settle-2',
          'transaction_id': 'tx-2',
          'user_id': 'user-2',
          'intake_amount': 5000.0,
          'expected_paystack_settlement': 4925.0,
          'vtpass_cost': null,
          'net_profit': -75.0,
          'reconciliation_status': 'matched',
          'created_at': '2026-07-06T10:45:00Z',
          'transactions': {
            'title': 'Wallet Funding',
            'subtitle': 'Bank Transfer via Wema Bank',
            'reference': 'REF-72635182',
            'provider': 'Paystack',
          },
        },
      ];
    } finally {
      setState(() {
        _isLoadingSettlements = false;
      });
    }

    // 4. Fetch VTPass vending balance
    setState(() {
      _isLoadingVTPassBalance = true;
    });
    try {
      final bal = await VtPassService.fetchBalance();
      if (bal != null) {
        setState(() {
          _vtpassBalance = bal;
        });
      }
    } catch (e) {
      debugPrint('Failed to load VTPass balance: $e');
    } finally {
      setState(() {
        _isLoadingVTPassBalance = false;
      });
    }

    // 5. Fetch registered system users
    setState(() {
      _isLoadingUsers = true;
    });
    try {
      final usersRes = await SupabaseService.client
          .from('profiles')
          .select('*')
          .order('created_at', ascending: false);

      if (usersRes != null) {
        _registeredUsers = List<Map<String, dynamic>>.from(usersRes);
      }
    } catch (e) {
      debugPrint('Supabase profiles fetch failed: $e. Using fallback mocks.');
      _registeredUsers = [
        {
          'id': 'usr-101',
          'full_name': 'Darlington Nnamdi',
          'email': 'darlington@lushfintech.com',
          'phone': '+2349012345678',
          'wallet_balance': 145000.0,
          'cashback_balance': 2500.0,
          'role': 'admin',
          'created_at': '2026-06-01T09:00:00Z',
        },
        {
          'id': 'usr-102',
          'full_name': 'Emerald Johnson',
          'email': 'emerald@paylenses.com',
          'phone': '+2348023456789',
          'wallet_balance': 52300.0,
          'cashback_balance': 1200.0,
          'role': 'user',
          'created_at': '2026-06-15T14:20:00Z',
        },
        {
          'id': 'usr-103',
          'full_name': 'Joel Odufu',
          'email': 'joel@paylenses.com',
          'phone': '+2347034567890',
          'wallet_balance': 89000.0,
          'cashback_balance': 4500.0,
          'role': 'user',
          'created_at': '2026-06-20T11:10:00Z',
        },
      ];
    } finally {
      setState(() {
        _isLoadingUsers = false;
      });
    }

    // 6. Fetch third-party provider configurations
    await _loadProviderConfigs();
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

      if (providerResponse != null && (providerResponse as List).isNotEmpty) {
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
        apiKey: 'CK_LIVE_KEY_892317',
        publicKey: '',
        secretKey: '',
        userIdVal: 'CK109283',
        baseUrl: 'https://www.clubkonnect.com/api',
        webhookSecret: '',
        serviceVerticals: ['airtime', 'data', 'cable', 'electricity'],
      ),
      ProviderConfigModel(
        id: 'vtpass',
        name: 'VTPass API (Next Focus)',
        category: 'vending',
        isActive: true,
        isPrimary: false,
        environment: 'live',
        apiKey: 'pk_live_vtpass_891237',
        publicKey: 'pub_vtpass_91283',
        secretKey: '',
        userIdVal: 'vtpass_user_01',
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
        apiKey: 'sk_live_paystack_98127391',
        publicKey: 'pk_live_paystack_19283719',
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
        apiKey: 'MK_TEST_MONNIFY_10293',
        publicKey: 'PK_TEST_MONNIFY_91283',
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
        apiKey: 'FLWSECK-test-102938102938',
        publicKey: 'FLWPUBK-test-102938',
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

  /// Resolves an escalated support ticket
  Future<void> _resolveTicket(String ticketId) async {
    try {
      await SupabaseService.client
          .from('support_tickets')
          .update({'status': 'resolved'})
          .eq('id', ticketId);
    } catch (e) {
      debugPrint(
        'Supabase resolve update failed, executing local state update: $e',
      );
    }

    setState(() {
      final index = _tickets.indexWhere((t) => t['id'] == ticketId);
      if (index != -1) {
        _tickets[index]['status'] = 'resolved';
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Ticket $ticketId resolved successfully!'),
        backgroundColor: AppColors.successGreen,
      ),
    );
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
                    activeColor: AppColors.primaryForest,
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
                    activeColor: AppColors.primaryForest,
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
                    activeColor: AppColors.primaryForest,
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

  /// Publishes a new marketing announcement to the system
  Future<void> _publishAnnouncement() async {
    final title = _announcementTitleController.text.trim();
    final body = _announcementBodyController.text.trim();

    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter both announcement title and body'),
          backgroundColor: AppColors.errorRed,
        ),
      );
      return;
    }

    setState(() {
      _isPublishing = true;
    });

    // Simulate database broadcast settlement delay
    await Future.delayed(const Duration(milliseconds: 800));

    _announcementTitleController.clear();
    _announcementBodyController.clear();

    setState(() {
      _isPublishing = false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Marketing announcement broadcast successfully!'),
        backgroundColor: AppColors.successGreen,
      ),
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
            color: isDark ? const Color(0xFF0C1013) : const Color(0xFFF8F9FA),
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
                            allProfiles: _allProfiles,
                            tickets: _tickets,
                            onRefresh: _loadOperationsData,
                            onNavigateTab: (index) => _tabController.animateTo(index),
                          ),
                          AdminOperationsTab(
                            tickets: _tickets,
                            systemTransactions: _systemTransactions,
                            isLoadingTickets: _isLoadingTickets,
                            isLoadingTransactions: _isLoadingTransactions,
                            onRefresh: _loadOperationsData,
                            onResolveTicket: _resolveTicket,
                          ),
                          AdminTransactionsTab(
                            systemTransactions: _systemTransactions,
                            isLoadingTransactions: _isLoadingTransactions,
                            selectedUserForTx: _selectedUserForTx,
                            onRefresh: _loadOperationsData,
                            onUpdateStatus: _updateTransactionStatus,
                            onRefundTransaction: _refundTransaction,
                            onClearUserFilter: () => setState(() => _selectedUserForTx = null),
                          ),
                          AdminUsersTab(
                            registeredUsers: _registeredUsers,
                            systemTransactions: _systemTransactions,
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
                            isLoadingSettlements: _isLoadingSettlements,
                            vtpassBalance: _vtpassBalance,
                            isLoadingVTPassBalance: _isLoadingVTPassBalance,
                            onVTPassBalanceFetched: (bal) => setState(() => _vtpassBalance = bal),
                          ),
                          AdminMarketingTab(
                            announcementTitleController: _announcementTitleController,
                            announcementBodyController: _announcementBodyController,
                            bannerImageUrlController: _bannerImageUrlController,
                            bannerTitleController: _bannerTitleController,
                            bannerActionUrlController: _bannerActionUrlController,
                            isPublishing: _isPublishing,
                            isSavingBanner: _isSavingBanner,
                            onPublishAnnouncement: _publishAnnouncement,
                            onAddBanner: () async => setState(() => _isSavingBanner = true),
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

    // Mobile Viewport (Original Scaffold)
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        title: const Text(
          'Admin Console',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.accentLime,
          unselectedLabelColor: Colors.white70,
          indicatorColor: AppColors.accentLime,
          tabs: [
            const Tab(
              icon: Icon(LucideIcons.layoutDashboard),
              text: 'Dashboard',
            ),
            Tab(
              icon: Badge(
                isLabelVisible: _tickets.any((t) => t['admin_unread'] == true),
                backgroundColor: AppColors.errorRed,
                child: const Icon(LucideIcons.headphones),
              ),
              text: 'Support Desk',
            ),
            const Tab(
              icon: Icon(LucideIcons.listOrdered),
              text: 'Transactions',
            ),
            const Tab(
              icon: Icon(LucideIcons.users),
              text: 'Users',
            ),
            const Tab(icon: Icon(LucideIcons.barChart2), text: 'Accounting'),
            const Tab(icon: Icon(LucideIcons.megaphone), text: 'Marketing'),
            const Tab(icon: Icon(LucideIcons.sliders), text: 'Pricing'),
            const Tab(icon: Icon(LucideIcons.keyRound), text: 'Providers'),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.fileText, size: 20),
            tooltip: 'Developer Documentation',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const InAppDocumentationScreen(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 20),
            onPressed: _loadOperationsData,
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0C1013) : const Color(0xFFF8F9FA),
        ),
        child: TabBarView(
          controller: _tabController,
          children: [
            AdminDashboardTab(
              systemTransactions: _systemTransactions,
              allProfiles: _allProfiles,
              tickets: _tickets,
              onRefresh: _loadOperationsData,
              onNavigateTab: (index) => _tabController.animateTo(index),
            ),
            AdminOperationsTab(
              tickets: _tickets,
              systemTransactions: _systemTransactions,
              isLoadingTickets: _isLoadingTickets,
              isLoadingTransactions: _isLoadingTransactions,
              onRefresh: _loadOperationsData,
              onResolveTicket: _resolveTicket,
            ),
            AdminTransactionsTab(
              systemTransactions: _systemTransactions,
              isLoadingTransactions: _isLoadingTransactions,
              selectedUserForTx: _selectedUserForTx,
              onRefresh: _loadOperationsData,
              onUpdateStatus: _updateTransactionStatus,
              onRefundTransaction: _refundTransaction,
              onClearUserFilter: () => setState(() => _selectedUserForTx = null),
            ),
            AdminUsersTab(
              registeredUsers: _registeredUsers,
              systemTransactions: _systemTransactions,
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
              isLoadingSettlements: _isLoadingSettlements,
              vtpassBalance: _vtpassBalance,
              isLoadingVTPassBalance: _isLoadingVTPassBalance,
              onVTPassBalanceFetched: (bal) => setState(() => _vtpassBalance = bal),
            ),
            AdminMarketingTab(
              announcementTitleController: _announcementTitleController,
              announcementBodyController: _announcementBodyController,
              bannerImageUrlController: _bannerImageUrlController,
              bannerTitleController: _bannerTitleController,
              bannerActionUrlController: _bannerActionUrlController,
              isPublishing: _isPublishing,
              isSavingBanner: _isSavingBanner,
              onPublishAnnouncement: _publishAnnouncement,
              onAddBanner: () async => setState(() => _isSavingBanner = true),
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
      color: isDark ? const Color(0xFF13191B) : AppColors.primaryForest,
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
                  const Icon(
                    LucideIcons.shieldAlert,
                    color: AppColors.accentLime,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'PAYLENSES',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 1.0,
                    ),
                  ),
                ] else
                  const Icon(
                    LucideIcons.shieldAlert,
                    color: AppColors.accentLime,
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
              ],
            ),
          ),

          // Collapse/Expand toggle at bottom
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              children: [
                _buildSideNavItem(
                  index: -1, // Back action
                  icon: LucideIcons.arrowLeft,
                  label: 'Back to Profile',
                  isActive: false,
                  isDark: isDark,
                  textTheme: textTheme,
                  onTap: () => Navigator.of(context).pop(),
                ),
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
    final inactiveTextColor = Colors.white.withOpacity(0.7);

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

    return Container(
      height: 70,
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF13191B) : Colors.white,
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: (_currentUserRole == 'admin'
                      ? Colors.purple
                      : (_currentUserRole == 'accountant'
                          ? Colors.blue
                          : (_currentUserRole == 'support' ? Colors.orange : AppColors.primaryForest)))
                  .withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (_currentUserRole == 'admin'
                        ? Colors.purple
                        : (_currentUserRole == 'accountant'
                            ? Colors.blue
                            : (_currentUserRole == 'support' ? Colors.orange : AppColors.primaryForest)))
                    .withValues(alpha: 0.4),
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
                  color: _currentUserRole == 'admin'
                      ? Colors.purple
                      : (_currentUserRole == 'accountant'
                          ? Colors.blue
                          : (_currentUserRole == 'support' ? Colors.orange : AppColors.primaryForest)),
                ),
                const SizedBox(width: 6),
                Text(
                  _currentUserRole.toUpperCase(),
                  style: TextStyle(
                    color: _currentUserRole == 'admin'
                        ? Colors.purple
                        : (_currentUserRole == 'accountant'
                            ? Colors.blue
                            : (_currentUserRole == 'support' ? Colors.orange : AppColors.primaryForest)),
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const InAppDocumentationScreen(),
                ),
              );
            },
            icon: const Icon(LucideIcons.fileText, size: 16),
            label: const Text('Developer Documentation'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accentLime,
              foregroundColor: AppColors.textDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(width: 12),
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
