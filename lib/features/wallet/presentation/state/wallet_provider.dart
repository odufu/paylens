import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:mspay/core/services/device_fingerprint_service.dart';
import 'package:mspay/core/services/pricing_service.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/data/models/beneficiary_model.dart';
import 'package:mspay/features/wallet/data/models/budget_model.dart';
import 'package:mspay/features/wallet/data/models/bonus_unlock_rule_model.dart';

class WalletRecipientPreview {
  final bool found;
  final String? id;
  final String fullName;
  final String? avatarUrl;
  final String walletId;
  final String phoneE164;
  final bool kycVerified;
  final bool accountActive;
  final bool isSelf;
  final String? message;

  const WalletRecipientPreview({
    required this.found,
    this.id,
    this.fullName = '',
    this.avatarUrl,
    this.walletId = '',
    this.phoneE164 = '',
    this.kycVerified = false,
    this.accountActive = true,
    this.isSelf = false,
    this.message,
  });

  factory WalletRecipientPreview.fromJson(Map<String, dynamic> json) =>
      WalletRecipientPreview(
        found: json['found'] == true,
        id: json['id']?.toString(),
        fullName: (json['full_name'] ?? '').toString(),
        avatarUrl: json['avatar_url']?.toString(),
        walletId: (json['wallet_id'] ?? '').toString(),
        phoneE164: (json['phone_e164'] ?? '').toString(),
        kycVerified: json['kyc_verified'] == true,
        accountActive: json['account_active'] != false,
        isSelf: json['is_self'] == true,
        message: json['message']?.toString(),
      );
}

class WalletProvider extends ChangeNotifier {
  final _uuid = const Uuid();
  
  double _balance = 0.00;
  bool _isBalanceVisible = true;
  String _paystackAccountNumber = 'Verify BVN to activate'; // Paystack dedicated account number
  String _paystackBankName = 'Not Activated'; // Paystack partner bank name
  String _paystackCustomerCode = 'UNVERIFIED'; // Paystack customer reference code
  int _loyaltyPoints = 0; // Customer loyalty/reward points
  bool _kycVerified = false; // Is BVN verification completed?
  double _cashbackBalance = 0.00; // Customer cashback balance (LensPoints)
  double _bonusBalance = 0.00; // Promotional locked bonus balance
  List<BonusUnlockRuleModel> _bonusRules = [];
  String _referralCode = '';
  double _referralBonusAmount = 1000.0;
  double _referralFundingPct = 0.1;
  int _referralMaxFundings = 100;
  int _referralsCount = 0;
  double _referralCommissionEarned = 0.0;
  bool _hasSeededTxStatus = false;
  final Map<String, TransactionStatus> _seenTxStatus = {};
  final List<TransactionModel> _pendingScheduledCelebrations = [];
  String? _lastTransferError;
  
  List<TransactionModel> _transactions = [];
  List<BeneficiaryModel> _beneficiaries = [];
  List<BudgetModel> _budgets = [];
  bool _isSyncing = false;
  RealtimeChannel? _transactionChannel; // Realtime subscription channel (profiles + transactions + budgets)
  Timer? _realtimeSyncDebounce; // Coalesces rapid multi-table events into one clean refresh
  Timer? _pendingPollTimer; // Background timer for auto-requerying pending transactions
  bool _isPollingPending = false;
  List<Map<String, dynamic>> _marketingBanners = [];
  Map<String, String> _serviceIconUrls = {};

  double _electricityFee = 50.00;
  double _cableFee = 50.00;
  double _transferFee = 25.00;
  double _pointsRate = 0.0075;

  double _airtimeMarkupPercent = 0.0;
  double _airtimeMarkupFlat = 0.0;
  double _dataMarkupPercent = 0.0;
  double _dataMarkupFlat = 0.0;
  double _cableMarkupPercent = 0.0;
  double _cableMarkupFlat = 0.0;
  double _electricityMarkupPercent = 0.0;
  double _electricityMarkupFlat = 0.0;

  double _airtimeMtnTotalComm = 3.0;
  double _airtimeMtnAdminShare = 2.25;
  double _airtimeGloTotalComm = 8.0;
  double _airtimeGloAdminShare = 6.0;
  double _airtime9mobileTotalComm = 7.0;
  double _airtime9mobileAdminShare = 5.25;
  double _airtimeAirtelTotalComm = 3.0;
  double _airtimeAirtelAdminShare = 2.25;

  double _dataMtnTotalComm = 3.0;
  double _dataMtnAdminShare = 2.25;
  double _dataGloTotalComm = 4.0;
  double _dataGloAdminShare = 3.0;
  double _data9mobileTotalComm = 7.0;
  double _data9mobileAdminShare = 5.25;
  double _dataAirtelTotalComm = 3.0;
  double _dataAirtelAdminShare = 2.25;

  double _electricityTotalComm = 0.50;
  double _electricityAdminShare = 0.30;

  double _cableTotalComm = 1.00;
  double _cableAdminShare = 0.70;

  double _disbursementProviderFee = 100.0;
  double _disbursementBusinessFee = 10.0;
  double _disbursementAccountHolderFee = 10.0;
  double _budgetUnlockFeePct = 5.0;
  String _p2pTransferFeeMode = 'flat'; // 'none' | 'flat' | 'percent'
  double _p2pTransferFeeValue = 10.0;

  // Getters
  double get balance => _balance;
  double get cashbackBalance => _cashbackBalance;
  double get bonusBalance => _bonusBalance;
  List<BonusUnlockRuleModel> get bonusRules => List.unmodifiable(_bonusRules);
  String get referralCode => _referralCode;
  String get referralLink =>
      _referralCode.isNotEmpty ? 'https://paylenze.com/?ref=$_referralCode' : '';
  double get referralBonusAmount => _referralBonusAmount;
  double get referralFundingPct => _referralFundingPct;
  int get referralMaxFundings => _referralMaxFundings;
  int get referralsCount => _referralsCount;
  double get referralCommissionEarned => _referralCommissionEarned;
  List<BonusUnlockRuleModel> get uncelebratedBonusRules =>
      _bonusRules.where((r) => r.needsCelebration).toList();
  List<TransactionModel> consumeScheduledBillCelebrations() {
    if (_pendingScheduledCelebrations.isEmpty) return const [];
    final copy = List<TransactionModel>.from(_pendingScheduledCelebrations);
    _pendingScheduledCelebrations.clear();
    return copy;
  }
  bool get isBalanceVisible => _isBalanceVisible;
  String get wemaAccountNumber => _paystackAccountNumber; // Backward compatibility alias
  String get sterlingAccountNumber => _kycVerified ? '8891827364' : 'Verify BVN to activate'; // Fallback Titan Trust account
  String get paystackAccountNumber => _paystackAccountNumber;
  String get paystackBankName => _paystackBankName;
  String get paystackCustomerCode => _paystackCustomerCode;
  int get loyaltyPoints => _loyaltyPoints;
  bool get kycVerified => _kycVerified;
  String? get lastTransferError => _lastTransferError;
  double get electricityFee => _electricityFee;
  double get cableFee => _cableFee;
  double get transferFee => _transferFee;
  double get pointsRate => _pointsRate;

  double get airtimeMarkupPercent => _airtimeMarkupPercent;
  double get airtimeMarkupFlat => _airtimeMarkupFlat;
  double get dataMarkupPercent => _dataMarkupPercent;
  double get dataMarkupFlat => _dataMarkupFlat;
  double get cableMarkupPercent => _cableMarkupPercent;
  double get cableMarkupFlat => _cableMarkupFlat;
  double get electricityMarkupPercent => _electricityMarkupPercent;
  double get electricityMarkupFlat => _electricityMarkupFlat;

  double get airtimeMtnTotalComm => _airtimeMtnTotalComm;
  double get airtimeMtnAdminShare => _airtimeMtnAdminShare;
  double get airtimeGloTotalComm => _airtimeGloTotalComm;
  double get airtimeGloAdminShare => _airtimeGloAdminShare;
  double get airtime9mobileTotalComm => _airtime9mobileTotalComm;
  double get airtime9mobileAdminShare => _airtime9mobileAdminShare;
  double get airtimeAirtelTotalComm => _airtimeAirtelTotalComm;
  double get airtimeAirtelAdminShare => _airtimeAirtelAdminShare;

  double get dataMtnTotalComm => _dataMtnTotalComm;
  double get dataMtnAdminShare => _dataMtnAdminShare;
  double get dataGloTotalComm => _dataGloTotalComm;
  double get dataGloAdminShare => _dataGloAdminShare;
  double get data9mobileTotalComm => _data9mobileTotalComm;
  double get data9mobileAdminShare => _data9mobileAdminShare;
  double get dataAirtelTotalComm => _dataAirtelTotalComm;
  double get dataAirtelAdminShare => _dataAirtelAdminShare;

  double get electricityTotalComm => _electricityTotalComm;
  double get electricityAdminShare => _electricityAdminShare;

  double get cableTotalComm => _cableTotalComm;
  double get cableAdminShare => _cableAdminShare;

  double get disbursementProviderFee => _disbursementProviderFee;
  double get disbursementBusinessFee => _disbursementBusinessFee;
  double get disbursementAccountHolderFee => _disbursementAccountHolderFee;
  double get disbursementTotalFee => _disbursementProviderFee + _disbursementBusinessFee + _disbursementAccountHolderFee;
  double get budgetUnlockFeePct => _budgetUnlockFeePct;
  String get p2pTransferFeeMode => _p2pTransferFeeMode;
  double get p2pTransferFeeValue => _p2pTransferFeeValue;

  /// Client preview matching server-authoritative fee calculation in transfer_wallet_by_phone.
  double computeP2pTransferFee(double amount) {
    if (amount <= 0) return 0.0;
    if (_p2pTransferFeeMode == 'percent') {
      final pct = _p2pTransferFeeValue.clamp(0.0, 50.0);
      return double.parse((amount * pct / 100.0).toStringAsFixed(2));
    }
    if (_p2pTransferFeeMode == 'flat') {
      final flat = _p2pTransferFeeValue.clamp(0.0, 50000.0);
      return double.parse(flat.toStringAsFixed(2));
    }
    return 0.0;
  }

  String get p2pTransferFeeSummary {
    if (_p2pTransferFeeMode == 'none' || _p2pTransferFeeValue <= 0) {
      return 'Free';
    }
    if (_p2pTransferFeeMode == 'percent') {
      final pct = _p2pTransferFeeValue.clamp(0.0, 50.0);
      return '${pct.toStringAsFixed(pct == pct.roundToDouble() ? 0 : 2)}%';
    }
    return '₦${_p2pTransferFeeValue.toStringAsFixed(_p2pTransferFeeValue == _p2pTransferFeeValue.roundToDouble() ? 0 : 2)}';
  }

  Map<String, double> previewBudgetUnlock(double lockedAmount) {
    final feePct = _budgetUnlockFeePct.clamp(0.0, 50.0);
    final fee = double.parse((lockedAmount * feePct / 100.0).toStringAsFixed(2));
    final refund = double.parse((lockedAmount - fee).clamp(0.0, double.infinity).toStringAsFixed(2));
    return {'feePct': feePct, 'fee': fee, 'refund': refund};
  }

  // Convenience price calculation helpers
  double getAirtimePrice(double basePrice) => basePrice * (1 + _airtimeMarkupPercent / 100) + _airtimeMarkupFlat;
  double getDataPrice(double basePrice) => basePrice * (1 + _dataMarkupPercent / 100) + _dataMarkupFlat;
  double getCablePrice(double basePrice) => basePrice * (1 + _cableMarkupPercent / 100) + _cableMarkupFlat;
  double getElectricityPrice(double basePrice) => basePrice * (1 + _electricityMarkupPercent / 100) + _electricityMarkupFlat;

  Map<String, double> getCommissionRates({required String serviceType, required String providerName}) {
    final cleanProvider = providerName.trim().toLowerCase();
    final cleanService = serviceType.trim().toLowerCase();

    double total = 0.0;
    double admin = 0.0;

    if (cleanService == 'airtime') {
      if (cleanProvider.contains('mtn')) {
        total = _airtimeMtnTotalComm;
        admin = _airtimeMtnAdminShare;
      } else if (cleanProvider.contains('glo')) {
        total = _airtimeGloTotalComm;
        admin = _airtimeGloAdminShare;
      } else if (cleanProvider.contains('9mobile') || cleanProvider.contains('etisalat')) {
        total = _airtime9mobileTotalComm;
        admin = _airtime9mobileAdminShare;
      } else if (cleanProvider.contains('airtel')) {
        total = _airtimeAirtelTotalComm;
        admin = _airtimeAirtelAdminShare;
      }
    } else if (cleanService == 'data') {
      if (cleanProvider.contains('mtn')) {
        total = _dataMtnTotalComm;
        admin = _dataMtnAdminShare;
      } else if (cleanProvider.contains('glo')) {
        total = _dataGloTotalComm;
        admin = _dataGloAdminShare;
      } else if (cleanProvider.contains('9mobile') || cleanProvider.contains('etisalat')) {
        total = _data9mobileTotalComm;
        admin = _data9mobileAdminShare;
      } else if (cleanProvider.contains('airtel')) {
        total = _dataAirtelTotalComm;
        admin = _dataAirtelAdminShare;
      }
    } else if (cleanService == 'electricity') {
      total = _electricityTotalComm;
      admin = _electricityAdminShare;
    } else if (cleanService == 'cable' || cleanService == 'cable tv') {
      total = _cableTotalComm;
      admin = _cableAdminShare;
    }

    return {
      'total': total,
      'admin': admin,
      'user': (total - admin) < 0.0 ? 0.0 : total - admin,
    };
  }

  List<TransactionModel> get transactions => _transactions;
  List<BeneficiaryModel> get beneficiaries => _beneficiaries;
  List<BudgetModel> get budgets => _budgets;
  bool get isSyncing => _isSyncing;
  List<Map<String, dynamic>> get marketingBanners => _marketingBanners;
  Map<String, String> get serviceIconUrls => _serviceIconUrls;

  String? serviceIconUrl(String serviceKey) {
    final url = _serviceIconUrls[serviceKey]?.trim();
    return (url != null && url.isNotEmpty) ? url : null;
  }

  double get availableBalance => _balance;

  double get lockedBudgetBalance {
    return _budgets
        .where((b) => b.status == 'active')
        .fold(0.0, (sum, item) => sum + item.amount);
  }

  String? get _userId => SupabaseService.client.auth.currentUser?.id;

  WalletProvider() {
    loadState();
    // Listen to Auth Changes to trigger auto-sync
    SupabaseService.client.auth.onAuthStateChange.listen((data) {
      _unsubscribeRealtime();
      loadState();
    });
  }

  /// Subscribe to live Postgres changes on profiles (balance/cashback),
  /// transactions (INSERT/UPDATE), and budgets for this user.
  void _subscribeToTransactionUpdates() {
    final uid = _userId;
    if (uid == null) return;

    _transactionChannel?.unsubscribe();
    _transactionChannel = SupabaseService.client
        .channel('wallet_live:$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'profiles',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: uid,
          ),
          callback: (payload) {
            debugPrint('WalletProvider: Realtime profile update received');
            _scheduleRealtimeSync();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'transactions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'profile_id',
            value: uid,
          ),
          callback: (payload) {
            debugPrint('WalletProvider: Realtime transaction event (${payload.eventType})');
            _scheduleRealtimeSync();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'budgets',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'profile_id',
            value: uid,
          ),
          callback: (payload) {
            debugPrint('WalletProvider: Realtime budget event (${payload.eventType})');
            _scheduleRealtimeSync();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'bonus_unlock_rules',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'profile_id',
            value: uid,
          ),
          callback: (payload) {
            debugPrint('WalletProvider: Realtime bonus rule event (${payload.eventType})');
            _scheduleRealtimeSync();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'service_icon_configs',
          callback: (payload) {
            debugPrint('WalletProvider: Realtime service icon update received');
            fetchServiceIcons();
          },
        )
        .subscribe();

    debugPrint('WalletProvider: Subscribed to live wallet/tx/budget realtime updates for $uid');
  }

  void _scheduleRealtimeSync() {
    _realtimeSyncDebounce?.cancel();
    _realtimeSyncDebounce = Timer(const Duration(milliseconds: 220), () {
      if (_userId != null) {
        unawaited(_syncWithSupabase());
      }
    });
  }

  void _unsubscribeRealtime() {
    _realtimeSyncDebounce?.cancel();
    _realtimeSyncDebounce = null;
    _transactionChannel?.unsubscribe();
    _transactionChannel = null;
    _pendingPollTimer?.cancel();
    _pendingPollTimer = null;
    _isPollingPending = false;
  }

  @override
  void dispose() {
    _unsubscribeRealtime();
    super.dispose();
  }

  /// Automatically requery all pending transactions with a vendor_reference every 25s
  void _startPendingTransactionPoller() {
    if (_pendingPollTimer != null && _pendingPollTimer!.isActive) return;
    _pendingPollTimer = Timer.periodic(const Duration(seconds: 25), (_) async {
      if (_isPollingPending) return;
      final pendingWithRef = _transactions.where(
        (tx) => tx.status == TransactionStatus.pending &&
            tx.category == TransactionCategory.bills &&
            tx.vendorReference != null &&
            tx.vendorReference!.isNotEmpty,
      ).toList();

      if (pendingWithRef.isEmpty) {
        _pendingPollTimer?.cancel();
        _pendingPollTimer = null;
        debugPrint('WalletProvider: No pending bills; stopped auto-poll.');
        return;
      }

      _isPollingPending = true;
      try {
        debugPrint('WalletProvider: Auto-polling ${pendingWithRef.length} pending bill(s)...');
        for (final tx in pendingWithRef) {
          await requeryTransaction(tx.vendorReference!);
        }
      } finally {
        _isPollingPending = false;
      }
    });
    debugPrint('WalletProvider: Started pending bill auto-poll (every 25s).');
  }

  /// Toggles visibility of the balance on the dashboard
  void toggleBalanceVisibility() {
    _isBalanceVisible = !_isBalanceVisible;
    _saveLocalPreferences();
    notifyListeners();
  }

  /// Loads wallet state: Syncs with Supabase if authenticated, otherwise loads local mockup
  Future<void> loadState() async {
    _isSyncing = true;
    notifyListeners();

    await fetchFeesConfig();
    await fetchMarketingBanners();
    await fetchServiceIcons();

    if (_userId != null) {
      await _syncWithSupabase();
      // Start realtime subscription after first successful sync (if not already)
      if (_transactionChannel == null) {
        _subscribeToTransactionUpdates();
      }
      // Start auto-poll if there are pending transactions with vendor references
      final hasPending = _transactions.any(
        (tx) => tx.status == TransactionStatus.pending &&
            tx.vendorReference != null &&
            tx.vendorReference!.isNotEmpty,
      );
      if (hasPending && _pendingPollTimer == null) {
        _startPendingTransactionPoller();
      }
    } else {
      await _loadLocalState();
    }

    _isSyncing = false;
    notifyListeners();
  }

  /// Fetches platform-wide public fees configuration via safe RPC (no internal commission columns exposed).
  Future<void> fetchFeesConfig() async {
    try {
      final raw = await SupabaseService.client.rpc('get_public_fees_config');
      final config = raw is Map ? Map<String, dynamic>.from(raw) : null;

      if (config != null && config.isNotEmpty) {
        _electricityFee = (config['electricity_fee'] as num? ?? _electricityFee).toDouble();
        _cableFee = (config['cable_fee'] as num? ?? _cableFee).toDouble();
        _transferFee = (config['transfer_fee'] as num? ?? _transferFee).toDouble();
        _pointsRate = (config['points_rate'] as num? ?? _pointsRate).toDouble();

        _airtimeMarkupPercent = (config['airtime_markup_percent'] as num? ?? 0.0).toDouble();
        _airtimeMarkupFlat = (config['airtime_markup_flat'] as num? ?? 0.0).toDouble();
        _dataMarkupPercent = (config['data_markup_percent'] as num? ?? 0.0).toDouble();
        _dataMarkupFlat = (config['data_markup_flat'] as num? ?? 0.0).toDouble();
        _cableMarkupPercent = (config['cable_markup_percent'] as num? ?? 0.0).toDouble();
        _cableMarkupFlat = (config['cable_markup_flat'] as num? ?? 0.0).toDouble();
        _electricityMarkupPercent = (config['electricity_markup_percent'] as num? ?? 0.0).toDouble();
        _electricityMarkupFlat = (config['electricity_markup_flat'] as num? ?? 0.0).toDouble();

        _disbursementBusinessFee = (config['disbursement_business_fee'] as num? ?? 10.0).toDouble();
        _disbursementAccountHolderFee = (config['disbursement_account_holder_fee'] as num? ?? 10.0).toDouble();
        _budgetUnlockFeePct = (config['budget_unlock_fee_pct'] as num? ?? 0.0).toDouble();
        final rawFeeMode = (config['p2p_transfer_fee_mode'] ?? 'flat').toString();
        _p2pTransferFeeMode = (rawFeeMode == 'none' || rawFeeMode == 'flat' || rawFeeMode == 'percent')
            ? rawFeeMode
            : 'flat';
        _p2pTransferFeeValue = (config['p2p_transfer_fee_value'] as num? ?? 0.0).toDouble();
      }
      await PricingService.refresh();
    } catch (e) {
      debugPrint('Failed to fetch public fees config: $e. Using default local values.');
    }
  }

  /// Synchronizes state with Supabase tables
  Future<void> _syncWithSupabase() async {
    final uid = _userId;
    if (uid == null) return;

    // 1. Fetch Profile (Balance & Virtual Account)
    try {
      final profile = await SupabaseService.client
          .from('profiles')
          .select()
          .eq('id', uid)
          .maybeSingle();

      if (profile != null) {
        _balance = (profile['wallet_balance'] as num).toDouble();
        _cashbackBalance = ((profile['cashback_balance'] ?? 0.0) as num).toDouble();
        _bonusBalance = ((profile['bonus_balance'] ?? 0.0) as num).toDouble();
        _referralCode = (profile['referral_code'] ?? '').toString().toUpperCase();
        _loyaltyPoints = (profile['loyalty_points'] ?? 0) as int;
        _kycVerified = (profile['kyc_verified'] ?? false) as bool;
        
        if (_kycVerified) {
          final dbAcc = profile['paystack_account_number'];
          if (dbAcc == null || dbAcc == '3091827364' || dbAcc == 'Verify BVN to activate') {
            _paystackAccountNumber = 'Pending provisioning';
            _paystackBankName = profile['paystack_bank_name'] ?? 'Not Activated';
            _paystackCustomerCode = profile['paystack_customer_code'] ?? 'PENDING';
          } else {
            _paystackAccountNumber = dbAcc;
            _paystackBankName = profile['paystack_bank_name'] ?? 'Wema Bank';
            _paystackCustomerCode = profile['paystack_customer_code'] ?? 'CUST_PENDING';
          }
        } else {
          _paystackAccountNumber = 'Verify BVN to activate';
          _paystackBankName = 'Not Activated';
          _paystackCustomerCode = 'UNVERIFIED';
        }
      }
    } catch (e) {
      debugPrint('Error syncing profile from Supabase: $e');
      // Keep authenticated state clean instead of injecting demo mock transactions.
    }

    // 2. Fetch Transactions
    try {
      final txData = await SupabaseService.client
          .from('transactions')
          .select()
          .eq('profile_id', uid)
          .order('created_at', ascending: false);

      _transactions = (txData as List).map((row) {
        return TransactionModel(
          id: row['id'],
          title: row['title'],
          subtitle: row['subtitle'],
          amount: (row['amount'] as num).toDouble(),
          date: DateTime.parse(row['created_at']),
          category: TransactionCategory.values.firstWhere(
            (e) => e.name == row['category'],
            orElse: () => TransactionCategory.wallet,
          ),
          status: TransactionStatus.values.firstWhere(
            (e) => e.name == row['status'],
            orElse: () => TransactionStatus.pending,
          ),
          reference: row['reference'] ?? 'REF-${row['id']}',
          provider: row['provider'] ?? 'Unknown',
          vendorReference: row['vendor_reference']?.toString(),
        );
      }).toList();

      // Detect newly completed scheduled/budget bill executions for confetti overlay
      if (!_hasSeededTxStatus) {
        for (final tx in _transactions) {
          _seenTxStatus[tx.id] = tx.status;
        }
        _hasSeededTxStatus = true;
      } else {
        for (final tx in _transactions) {
          final prev = _seenTxStatus[tx.id];
          _seenTxStatus[tx.id] = tx.status;
          final justSucceeded = tx.status == TransactionStatus.success && prev != TransactionStatus.success;
          if (!justSucceeded) continue;
          final titleL = tx.title.toLowerCase();
          final subL = tx.subtitle.toLowerCase();
          final isScheduledBill = tx.category == TransactionCategory.budget ||
              titleL.contains('scheduled') ||
              titleL.contains('auto ') ||
              titleL.contains('recurring') ||
              subL.contains('budget vending') ||
              subL.contains('scheduled') ||
              subL.contains('bulk run') ||
              subL.contains('auto-exec');
          if (isScheduledBill && tx.amount < 0) {
            _pendingScheduledCelebrations.add(tx);
          }
        }
      }
    } catch (e) {
      debugPrint('Error syncing transactions from Supabase: $e');
    }

    // 3. Fetch Beneficiaries
    try {
      final benData = await SupabaseService.client
          .from('beneficiaries')
          .select()
          .eq('profile_id', uid)
          .order('created_at', ascending: false);

      _beneficiaries = (benData as List).map((row) {
        return BeneficiaryModel(
          id: row['id'],
          name: row['name'],
          accountNumber: row['account_number'],
          bankName: row['bank_name'],
          initials: row['initials'],
        );
      }).toList();
    } catch (e) {
      debugPrint('Error syncing beneficiaries from Supabase: $e');
    }

    // 4. Fetch Budgets
    try {
      final budgetData = await SupabaseService.client
          .from('budgets')
          .select()
          .eq('profile_id', uid)
          .order('created_at', ascending: false);

      _budgets = (budgetData as List).map((row) {
        return BudgetModel.fromJson(row);
      }).toList();
    } catch (e) {
      debugPrint('Error syncing budgets from Supabase: $e');
    }

    // 4b. Fetch Bonus Unlock Rules
    try {
      final ruleData = await SupabaseService.client
          .from('bonus_unlock_rules')
          .select()
          .eq('profile_id', uid)
          .order('tier_order', ascending: true)
          .order('created_at', ascending: true);

      _bonusRules = (ruleData as List)
          .map((row) => BonusUnlockRuleModel.fromJson(Map<String, dynamic>.from(row)))
          .toList();
    } catch (e) {
      debugPrint('Error syncing bonus_unlock_rules from Supabase: $e');
    }

    // 4c. Fetch Referral Config & Stats
    try {
      final refCfg = await SupabaseService.client
          .from('referral_config')
          .select('bonus_per_referral, funding_commission_pct, max_rewarded_fundings')
          .eq('id', 'main')
          .maybeSingle();
      if (refCfg != null) {
        _referralBonusAmount = (refCfg['bonus_per_referral'] as num?)?.toDouble() ?? 1000.0;
        _referralFundingPct = (refCfg['funding_commission_pct'] as num?)?.toDouble() ?? 0.1;
        _referralMaxFundings = (refCfg['max_rewarded_fundings'] as num?)?.toInt() ?? 100;
      }
      final refRows = await SupabaseService.client
          .from('referrals')
          .select('commission_earned')
          .eq('referrer_id', uid);
      final list = List<Map<String, dynamic>>.from(refRows);
      _referralsCount = list.length;
      _referralCommissionEarned = list.fold<double>(
        0.0,
        (s, r) => s + ((r['commission_earned'] as num?)?.toDouble() ?? 0.0),
      );
    } catch (e) {
      debugPrint('Error syncing referrals from Supabase: $e');
    }

    // Ensure background auto-poll starts whenever any pending bill with a vendor_ref exists
    final hasPendingBill = _transactions.any(
      (tx) => tx.status == TransactionStatus.pending &&
          tx.category == TransactionCategory.bills &&
          tx.vendorReference != null &&
          tx.vendorReference!.isNotEmpty,
    );
    if (hasPendingBill) {
      _startPendingTransactionPoller();
    }

    // Always notify listeners so Realtime pushes immediately repaint balance & history
    notifyListeners();
  }

  /// Simulates funding only in unauthenticated local demo mode.
  /// Authenticated wallet credits MUST originate from the verified Paystack webhook RPC.
  Future<void> fundWallet(double amount, {String sourceBank = 'Access Bank'}) async {
    final uid = _userId;
    if (uid != null) {
      throw Exception(
        'Direct client-side wallet funding is disabled for security. Please use Paystack checkout or your dedicated virtual account.',
      );
    }

    final reference = 'DEMO-${_uuid.v4().substring(0, 8).toUpperCase()}';
    // Local Fallback (unauthenticated preview only)
    _balance += amount;
    final tx = TransactionModel(
      id: _uuid.v4(),
      title: 'Wallet Funding',
      subtitle: 'Bank Transfer via $sourceBank',
      amount: amount,
      date: DateTime.now(),
      category: TransactionCategory.wallet,
      status: TransactionStatus.success,
      reference: reference,
      provider: 'Paystack',
    );
    _transactions.insert(0, tx);
    await _saveLocalState();
    notifyListeners();
  }

  /// Adds loyalty points locally in preview mode only; server computes points on real bills.
  Future<void> addLoyaltyPoints(int points) async {
    if (_userId != null) {
      debugPrint('Blocked direct client-side loyalty point mutation; points are awarded server-side.');
      return;
    }
    _loyaltyPoints += points;
    await _saveLocalState();
    notifyListeners();
  }

  /// Redeems loyalty points to wallet cash atomically via server-side RPC (1 point = ₦1.00)
  Future<bool> redeemPointsToCash(int pointsToRedeem) async {
    if (pointsToRedeem <= 0 || _loyaltyPoints < pointsToRedeem) {
      return false;
    }

    final uid = _userId;
    if (uid == null) return false;

    _isSyncing = true;
    notifyListeners();

    try {
      final res = await SupabaseService.client.rpc('redeem_loyalty_points', params: {
        'p_points': pointsToRedeem,
      });

      if (res is Map && res['success'] == true) {
        await _syncWithSupabase();
        _isSyncing = false;
        notifyListeners();
        return true;
      }

      _isSyncing = false;
      notifyListeners();
      return false;
    } catch (e) {
      debugPrint('Failed to redeem loyalty points: $e');
      _isSyncing = false;
      notifyListeners();
      return false;
    }
  }

  /// Securely verifies user's BVN and date of birth, then provisions virtual accounts
  Future<bool> verifyBvnAndProvisionWallet({
    required String bvn,
    required String dob,
  }) async {
    if (bvn.length != 11 || int.tryParse(bvn) == null) {
      throw Exception('Invalid BVN length. Must be exactly 11 digits.');
    }

    _isSyncing = true;
    notifyListeners();

    try {
      // Call the Supabase Edge Function to verify and create the dedicated account
      final response = await SupabaseService.client.functions.invoke(
        'paystack-dedicated-account',
        body: {
          'bvn': bvn,
          'dob': dob,
        },
      );

      if (response.status != 200) {
        final errorMsg = response.data?['error'] ?? 'Provisioning virtual accounts failed.';
        throw Exception(errorMsg);
      }

      await _syncWithSupabase();
      _isSyncing = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('BVN Verification failed: $e');
      _isSyncing = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Initializes a secure payment gateway session via Paystack.
  /// Returns the authorization URL to load in the browser.
  Future<String?> initializePayment(double amount, {String? callbackUrl}) async {
    if (amount <= 0) {
      throw Exception('Please enter a valid amount greater than 0.');
    }

    _isSyncing = true;
    notifyListeners();

    try {
      final Map<String, dynamic> bodyData = {
        'amount': amount,
      };
      if (callbackUrl != null) {
        bodyData['callback_url'] = callbackUrl;
      }

      final response = await SupabaseService.client.functions.invoke(
        'paystack-initialize-transaction',
        body: bodyData,
      );

      _isSyncing = false;
      notifyListeners();

      if (response.status != 200) {
        final errorMsg = response.data?['error'] ?? 'Failed to initialize payment.';
        throw Exception(errorMsg);
      }

      return response.data?['authorization_url'] as String?;
    } catch (e) {
      debugPrint('Payment initialization failed: $e');
      _isSyncing = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Initiates a personalized temporary Paystack bank-transfer account for in-app funding.
  /// Throws a Map-like message prefixed with `FALLBACK_CHECKOUT:` if Pay with Transfer
  /// is disabled/unavailable so the UI can cleanly offer Paystack Card/USSD Checkout.
  Future<Map<String, dynamic>> initiateBankTransfer(double amount) async {
    if (amount <= 0) {
      throw Exception('Please enter a valid amount greater than 0.');
    }

    _isSyncing = true;
    notifyListeners();

    try {
      final response = await SupabaseService.client.functions.invoke(
        'paystack-bank-transfer',
        body: {'action': 'initiate', 'amount': amount},
      );

      _isSyncing = false;
      notifyListeners();

      final data = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{};

      if (response.status != 200 || data['success'] != true) {
        final msg = (data['error'] ?? 'Bank transfer funding is temporarily unavailable.').toString();
        if (data['fallback_checkout'] == true) {
          throw Exception('FALLBACK_CHECKOUT:$msg');
        }
        throw Exception(msg);
      }

      return data;
    } catch (e) {
      debugPrint('Bank transfer initialization failed: $e');
      _isSyncing = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Airtime-to-Cash credits must be confirmed by a verified provider webhook in production.
  Future<void> receiveAirtimeToCash({
    required double faceValue,
    required double payoutAmount,
    required String network,
    required String senderPhone,
  }) async {
    final uid = _userId;
    if (uid != null) {
      throw Exception(
        'Airtime-to-cash wallet credits require server-side provider webhook verification.',
      );
    }

    final reference = 'ATC-${_uuid.v4().substring(0, 8).toUpperCase()}';
    final title = '$network Airtime to Cash';
    final subtitle = 'Converted ₦${faceValue.toStringAsFixed(0)} from $senderPhone';

    // Local Fallback (unauthenticated preview only)
    _balance += payoutAmount;
    final tx = TransactionModel(
      id: _uuid.v4(),
      title: title,
      subtitle: subtitle,
      amount: payoutAmount,
      date: DateTime.now(),
      category: TransactionCategory.wallet,
      status: TransactionStatus.success,
      reference: reference,
      provider: 'Aimtoget',
    );
    _transactions.insert(0, tx);
    await _saveLocalState();
    notifyListeners();
  }

  /// Looks up a PayLenze wallet recipient by phone number (Wallet ID).
  Future<WalletRecipientPreview> lookupWalletByPhone(String phone) async {
    final uid = _userId;
    if (uid == null) {
      return const WalletRecipientPreview(
        found: false,
        message: 'Please sign in to look up a Wallet ID.',
      );
    }
    try {
      final res = await SupabaseService.client.rpc(
        'lookup_wallet_recipient',
        params: {'p_phone': phone},
      );
      if (res is Map) {
        return WalletRecipientPreview.fromJson(Map<String, dynamic>.from(res));
      }
      return const WalletRecipientPreview(
        found: false,
        message: 'Could not verify this Wallet ID.',
      );
    } catch (e) {
      debugPrint('lookup_wallet_recipient failed: $e');
      return WalletRecipientPreview(
        found: false,
        message: 'Lookup failed: ${e.toString().replaceAll('Exception: ', '')}',
      );
    }
  }

  /// Transfers money atomically to another PayLenze user via phone Wallet ID.
  Future<Map<String, dynamic>?> transferToWallet({
    required String recipientPhone,
    required double amount,
    String? narrative,
    String? idempotencyKey,
  }) async {
    _lastTransferError = null;
    if (amount < 10) {
      _lastTransferError = 'Minimum wallet transfer amount is ₦10.00.';
      notifyListeners();
      return null;
    }
    if (_balance < amount) {
      _lastTransferError = 'Insufficient wallet balance.';
      notifyListeners();
      return null;
    }
    final uid = _userId;
    if (uid == null) {
      _lastTransferError = 'Please sign in to send wallet transfers.';
      notifyListeners();
      return null;
    }

    try {
      final deviceHash = await DeviceFingerprintService.getDeviceHash();
      final res = await SupabaseService.client.rpc(
        'transfer_wallet_by_phone',
        params: {
          'p_recipient_phone': recipientPhone,
          'p_amount': amount,
          'p_narrative': narrative?.trim(),
          'p_device_hash': deviceHash,
          'p_idempotency_key': idempotencyKey,
        },
      );
      if (res is Map && res['success'] == true) {
        await _syncWithSupabase();
        return Map<String, dynamic>.from(res);
      }
      _lastTransferError = (res is Map ? res['message']?.toString() : null) ??
          'Transfer could not be completed.';
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('transfer_wallet_by_phone failed: $e');
      _lastTransferError = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Debits wallet for bill payment atomically via server-side RPC (server computes cashback & points).
  Future<bool> payBill({
    required double amount,
    required String serviceName,
    required String billDetails,
    required TransactionCategory category,
    String gateway = 'ClubKonnect',
    String? vendorReference,
    double? baseAmount,
    String? serviceType,
    String? providerName,
    String? packageCode,
    bool isBudgetExecution = false,
    String? budgetId,
    double cashbackApplied = 0.0,
  }) async {
    final uid = _userId;
    if (uid == null && !isBudgetExecution && (_balance + _cashbackBalance) < amount) return false;
    final reference = '${gateway == 'ClubKonnect' ? 'CK' : 'VTP'}-${_uuid.v4().substring(0, 8).toUpperCase()}';

    if (uid != null) {
      try {
        final res = await SupabaseService.client.rpc('debit_wallet_for_bill', params: {
          'p_amount': amount,
          'p_service_name': serviceName,
          'p_bill_details': billDetails,
          'p_category': category.name,
          'p_gateway': gateway,
          'p_reference': reference,
          'p_vendor_reference': vendorReference,
          'p_status': 'success',
          'p_cashback_applied': cashbackApplied,
          'p_base_amount': baseAmount,
          'p_service_type': serviceType,
          'p_provider_name': providerName,
          'p_is_budget_execution': isBudgetExecution,
          'p_package_code': packageCode,
          'p_budget_id': budgetId,
        });

        if (res is Map && res['success'] == true) {
          await _syncWithSupabase();
          await _checkAndDeductFromMatchingBudget(
            serviceName: serviceName,
            billDetails: billDetails,
            amount: amount,
          );
          return true;
        }
        return false;
      } catch (e) {
        debugPrint('Supabase debit_wallet_for_bill RPC failed: $e');
        return false;
      }
    }

    // Local Fallback
    if (!isBudgetExecution) {
      final double walletDeduction = amount - cashbackApplied;
      _balance -= walletDeduction;
      _cashbackBalance = cashbackApplied > 0.0 ? 0.0 : _cashbackBalance;
    }
    final tx = TransactionModel(
      id: _uuid.v4(),
      title: serviceName,
      subtitle: billDetails,
      amount: -amount,
      date: DateTime.now(),
      category: category,
      status: TransactionStatus.success,
      reference: reference,
      provider: 'ClubKonnect',
      vendorReference: vendorReference,
    );
    _transactions.insert(0, tx);
    await _checkAndDeductFromMatchingBudget(
      serviceName: serviceName,
      billDetails: billDetails,
      amount: amount,
    );
    await _saveLocalState();
    notifyListeners();
    return true;
  }

  /// Logs a failed bill transaction and automatically creates a support ticket in Supabase
  Future<String?> logFailedTransaction({
    required double amount,
    required String serviceName,
    required String billDetails,
    required TransactionCategory category,
    required String errorReason,
    String gateway = 'ClubKonnect',
    String? vendorReference,
    bool skipTransactionInsert = false,
    String? existingTransactionId,
  }) async {
    final uid = _userId;
    final txId = (existingTransactionId != null && existingTransactionId.isNotEmpty)
        ? existingTransactionId
        : _uuid.v4();
    final reference = '${gateway == 'ClubKonnect' ? 'CK' : 'VTP'}-FAIL-${_uuid.v4().substring(0, 8).toUpperCase()}';
    final ticketId = '#TKT-${(10000 + (_uuid.v4().hashCode % 90000)).abs()}';

    if (uid != null) {
      try {
        // 1. Insert failed transaction record ONLY if server didn't already record & auto-reverse it
        if (!skipTransactionInsert) {
          final Map<String, dynamic> insertData = {
            'id': txId,
            'profile_id': uid,
            'title': serviceName,
            'subtitle': '$billDetails (Failed: $errorReason)',
            'amount': -amount,
            'category': category.name,
            'status': 'failed',
            'reference': reference,
            'provider': gateway,
          };
          if (vendorReference != null) {
            insertData['vendor_reference'] = vendorReference;
          }

          await SupabaseService.client.from('transactions').insert(insertData);
        }

        // 2. Insert Support Ticket referencing the failed transaction
        await SupabaseService.client.from('support_tickets').insert({
          'id': ticketId,
          'profile_id': uid,
          'transaction_id': (skipTransactionInsert && (existingTransactionId == null || existingTransactionId.isEmpty))
              ? null
              : txId,
          'title': 'Failed $serviceName',
          'description': 'Automated Ticket: Attempted to pay ₦$amount for $billDetails. API returned error: "$errorReason".',
          'status': 'escalated',
        });

        await _syncWithSupabase();
        return ticketId;
      } catch (e) {
        debugPrint('Failed to log transaction error in Supabase: $e');
      }
    }

    // Local fallback support logging
    final tx = TransactionModel(
      id: txId,
      title: serviceName,
      subtitle: '$billDetails (Failed: $errorReason)',
      amount: -amount,
      date: DateTime.now(),
      category: category,
      status: TransactionStatus.failed,
      reference: reference,
      provider: 'ClubKonnect',
      vendorReference: vendorReference,
    );
    _transactions.insert(0, tx);
    await _saveLocalState();
    notifyListeners();
    return ticketId;
  }

  /// Logs a pending transaction (deducts balance atomically and creates ticket)
  Future<String?> logPendingTransaction({
    required double amount,
    required String serviceName,
    required String billDetails,
    required TransactionCategory category,
    required String errorReason,
    String gateway = 'ClubKonnect',
    String? vendorReference,
    double? baseAmount,
    String? serviceType,
    String? providerName,
    String? packageCode,
    bool isBudgetExecution = false,
    String? budgetId,
    double cashbackApplied = 0.0,
  }) async {
    final uid = _userId;
    if (uid == null && !isBudgetExecution && (_balance + _cashbackBalance) < amount) return null;
    final txId = _uuid.v4();
    final reference = '${gateway == 'ClubKonnect' ? 'CK' : 'VTP'}-PEND-${_uuid.v4().substring(0, 8).toUpperCase()}';
    final ticketId = '#TKT-${(10000 + (_uuid.v4().hashCode % 90000)).abs()}';

    if (uid != null) {
      try {
        final debitRes = await SupabaseService.client.rpc('debit_wallet_for_bill', params: {
          'p_amount': amount,
          'p_service_name': serviceName,
          'p_bill_details': '$billDetails (Pending: $errorReason)',
          'p_category': category.name,
          'p_gateway': gateway,
          'p_reference': reference,
          'p_vendor_reference': vendorReference,
          'p_status': 'pending',
          'p_cashback_applied': cashbackApplied,
          'p_base_amount': baseAmount,
          'p_service_type': serviceType,
          'p_provider_name': providerName,
          'p_is_budget_execution': isBudgetExecution,
          'p_package_code': packageCode,
          'p_budget_id': budgetId,
        });

        if (debitRes is! Map || debitRes['success'] != true) {
          return null;
        }
        final dbTxId = debitRes['transaction_id']?.toString();

        // Insert Support Ticket referencing the pending transaction
        await SupabaseService.client.from('support_tickets').insert({
          'id': ticketId,
          'profile_id': uid,
          'transaction_id': dbTxId,
          'title': 'Pending $serviceName',
          'description': 'Automated Ticket: Attempted to pay ₦$amount for $billDetails. API returned pending status. Requery required.',
          'issue_category': 'pending_bill',
          'status': 'escalated',
        });

        await _syncWithSupabase();
        await _checkAndDeductFromMatchingBudget(
          serviceName: serviceName,
          billDetails: billDetails,
          amount: amount,
        );
        return ticketId;
      } catch (e) {
        debugPrint('Failed to log pending transaction in Supabase: $e');
        return null;
      }
    }

    // Local Fallback
    _balance -= amount;
    final tx = TransactionModel(
      id: txId,
      title: serviceName,
      subtitle: '$billDetails (Pending: $errorReason)',
      amount: -amount,
      date: DateTime.now(),
      category: category,
      status: TransactionStatus.pending,
      reference: reference,
      provider: 'ClubKonnect',
      vendorReference: vendorReference,
    );
    _transactions.insert(0, tx);
    await _checkAndDeductFromMatchingBudget(
      serviceName: serviceName,
      billDetails: billDetails,
      amount: amount,
    );
    await _saveLocalState();
    notifyListeners();
    return ticketId;
  }

  /// Invokes Edge Function to requery a pending transaction status on active/original gateway
  Future<Map<String, dynamic>?> requeryTransaction(
    String vendorReference, {
    bool syncAfter = true,
  }) async {
    try {
      final response = await SupabaseService.client.functions
          .invoke(
            'vtpass',
            body: {
              'endpoint': 'requery',
              'body': {
                'vendor_reference': vendorReference,
              },
            },
          )
          .timeout(const Duration(seconds: 9));

      if (response.status == 200) {
        final data = response.data as Map<String, dynamic>?;
        final st = data?['status']?.toString().toLowerCase();
        if (syncAfter || st == 'success' || st == 'failed') {
          await _syncWithSupabase();
        }
        return data;
      }
    } catch (e) {
      debugPrint('Requery transaction failed: $e');
    }
    return null;
  }

  /// Fetches marketing banners / slides from the Supabase public.marketing_banners table.
  /// If it fails (e.g. table not created yet), falls back to default high-quality banner images.
  Future<void> fetchMarketingBanners() async {
    try {
      final response = await SupabaseService.client
          .from('marketing_banners')
          .select('*')
          .order('created_at', ascending: false);
      
      _marketingBanners = List<Map<String, dynamic>>.from(response);
    } catch (e) {
      debugPrint('Failed to fetch marketing banners: $e. Using local defaults.');
      _marketingBanners = [
        {
          'id': 'default-1',
          'image_url': 'https://images.unsplash.com/photo-1616077168712-fc6c788bc4ee?w=800&auto=format&fit=crop&q=60',
          'title': 'PayLenze Budgeting: Lock and Save Automatically!',
          'action_url': '/budgeting'
        },
        {
          'id': 'default-2',
          'image_url': 'https://images.unsplash.com/photo-1554224155-8d04cb21cd6c?w=800&auto=format&fit=crop&q=60',
          'title': 'Zero Outbound Transfer Fees - Limitless Transfers!',
          'action_url': '/transfers'
        },
        {
          'id': 'default-3',
          'image_url': 'https://images.unsplash.com/photo-1563013544-824ae1d704d3?w=800&auto=format&fit=crop&q=60',
          'title': 'Earn Cashback on every Bill & Subscription!',
          'action_url': '/loyalty'
        }
      ];
    }
    notifyListeners();
  }

  /// Uploads a marketing banner image (max 5 MB) to the public `marketing` Storage bucket.
  Future<String?> uploadMarketingBannerImage(Uint8List bytes, String extension) async {
    try {
      final cleanExt = ['jpg', 'jpeg', 'png', 'webp'].contains(extension.toLowerCase())
          ? extension.toLowerCase()
          : 'jpg';
      final contentType = cleanExt == 'png'
          ? 'image/png'
          : (cleanExt == 'webp' ? 'image/webp' : 'image/jpeg');
      final fileName = 'banner_${DateTime.now().millisecondsSinceEpoch}.$cleanExt';
      await SupabaseService.client.storage.from('marketing').uploadBinary(
            fileName,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: false),
          );
      return SupabaseService.client.storage.from('marketing').getPublicUrl(fileName);
    } catch (e) {
      debugPrint('Failed to upload marketing banner image: $e');
      return null;
    }
  }

  /// Returns banners targeting `'all'` languages or the user's currently selected language.
  List<Map<String, dynamic>> bannersForLanguage(String langCode) {
    final norm = langCode.trim().toLowerCase();
    return _marketingBanners.where((b) {
      final target = (b['target_language'] ?? 'all').toString().trim().toLowerCase();
      return target.isEmpty || target == 'all' || target == norm;
    }).toList();
  }

  /// Inserts a new marketing banner image into Supabase (title & URL text are optional when uploading).
  Future<bool> addMarketingBanner(
    String imageUrl,
    String title,
    String actionUrl, {
    String? actionType,
    Map<String, dynamic>? actionPayload,
    String targetLanguage = 'all',
  }) async {
    try {
      final cleanLang = ['all', 'en', 'ha', 'ig', 'yo'].contains(targetLanguage.toLowerCase())
          ? targetLanguage.toLowerCase()
          : 'all';
      await SupabaseService.client.from('marketing_banners').insert({
        'image_url': imageUrl.trim(),
        'title': title.trim(),
        'action_url': actionUrl.trim(),
        'action_type': (actionType == null || actionType == 'none' || actionType.trim().isEmpty)
            ? null
            : actionType.trim().toLowerCase(),
        'action_payload': actionPayload ?? const <String, dynamic>{},
        'target_language': cleanLang,
      });
      await fetchMarketingBanners();
      return true;
    } catch (e) {
      debugPrint('Failed to insert marketing banner: $e');
      return false;
    }
  }

  /// Updates tap action on an existing banner slide without re-uploading.
  Future<bool> updateMarketingBannerAction({
    required String id,
    String? actionType,
    String? actionUrl,
    Map<String, dynamic>? actionPayload,
  }) async {
    try {
      await SupabaseService.client.from('marketing_banners').update({
        'action_type': (actionType == null || actionType == 'none' || actionType.trim().isEmpty)
            ? null
            : actionType.trim().toLowerCase(),
        'action_url': (actionUrl ?? '').trim(),
        'action_payload': actionPayload ?? const <String, dynamic>{},
      }).eq('id', id);
      await fetchMarketingBanners();
      return true;
    } catch (e) {
      debugPrint('Failed to update marketing banner action: $e');
      return false;
    }
  }

  /// Deletes a marketing banner image from Supabase by ID
  Future<bool> deleteMarketingBanner(String id) async {
    try {
      await SupabaseService.client.from('marketing_banners').delete().eq('id', id);
      await fetchMarketingBanners();
      return true;
    } catch (e) {
      debugPrint('Failed to delete marketing banner: $e');
      return false;
    }
  }

  /// Fetches admin-configured animated GIF / custom icon URLs for the 8 Home services.
  /// Defaults gracefully to empty map (original Lucide icons) if offline or unset.
  Future<void> fetchServiceIcons() async {
    try {
      final rows = await SupabaseService.client
          .from('service_icon_configs')
          .select('service_key, icon_url, is_active');
      final next = <String, String>{};
      for (final row in (rows as List)) {
        final key = (row['service_key'] ?? '').toString().trim();
        final url = (row['icon_url'] ?? '').toString().trim();
        final active = row['is_active'] != false;
        if (key.isNotEmpty && active && url.isNotEmpty) {
          next[key] = url;
        }
      }
      _serviceIconUrls = next;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('service_icon_urls_json', jsonEncode(next));
      } catch (_) {}
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to fetch service_icon_configs: $e');
      if (_serviceIconUrls.isEmpty) {
        try {
          final prefs = await SharedPreferences.getInstance();
          final raw = prefs.getString('service_icon_urls_json');
          if (raw != null && raw.isNotEmpty) {
            final decoded = jsonDecode(raw) as Map<String, dynamic>;
            _serviceIconUrls = decoded.map((k, v) => MapEntry(k, v.toString()));
            notifyListeners();
          }
        } catch (_) {}
      }
    }
  }

  /// Uploads an animated GIF / PNG / WebP / JPG service icon (max 5 MB) to `marketing/service_icons/`.
  Future<String?> uploadServiceIconImage(
    String serviceKey,
    Uint8List bytes,
    String extension,
  ) async {
    try {
      final ext = extension.toLowerCase();
      final cleanExt = ['gif', 'png', 'jpg', 'jpeg', 'webp'].contains(ext) ? ext : 'gif';
      final contentType = cleanExt == 'gif'
          ? 'image/gif'
          : (cleanExt == 'png'
              ? 'image/png'
              : (cleanExt == 'webp' ? 'image/webp' : 'image/jpeg'));
      final fileName = 'service_icons/${serviceKey}_${DateTime.now().millisecondsSinceEpoch}.$cleanExt';
      await SupabaseService.client.storage.from('marketing').uploadBinary(
            fileName,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: false),
          );
      return SupabaseService.client.storage.from('marketing').getPublicUrl(fileName);
    } catch (e) {
      debugPrint('Failed to upload service icon: $e');
      return null;
    }
  }

  /// Saves (or resets with null/empty) a custom GIF/image URL for a Home service icon.
  Future<bool> updateServiceIcon(String serviceKey, String? iconUrl) async {
    try {
      final trimmed = iconUrl?.trim();
      final cleanUrl = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
      await SupabaseService.client.from('service_icon_configs').upsert({
        'service_key': serviceKey,
        'icon_url': cleanUrl,
        'is_active': true,
        'updated_by': _userId,
        'updated_at': DateTime.now().toIso8601String(),
      });
      await fetchServiceIcons();
      return true;
    } catch (e) {
      debugPrint('Failed to update service icon ($serviceKey): $e');
      return false;
    }
  }

  // --- LOCAL FALLBACK STATE PERSISTENCE ---

  Future<void> _loadLocalState() async {
    final prefs = await SharedPreferences.getInstance();
    _balance = prefs.getDouble('wallet_balance') ?? 0.00;
    _paystackAccountNumber = prefs.getString('paystack_account_num') ?? 'Verify BVN to activate';
    _paystackBankName = prefs.getString('paystack_bank_name') ?? 'Not Activated';
    _paystackCustomerCode = prefs.getString('paystack_customer_code') ?? 'UNVERIFIED';
    _loyaltyPoints = prefs.getInt('loyalty_points') ?? 0;
    _kycVerified = prefs.getBool('kyc_verified') ?? false;
    
    final txString = prefs.getString('transactions_list');
    if (txString != null) {
      final List decoded = jsonDecode(txString);
      _transactions = decoded.map((e) => TransactionModel.fromJson(e)).toList();
    } else {
      _transactions = _getDefaultTransactions();
    }
    
    final benString = prefs.getString('beneficiaries_list');
    if (benString != null) {
      final List decoded = jsonDecode(benString);
      _beneficiaries = decoded.map((e) => BeneficiaryModel.fromJson(e)).toList();
    } else {
      _beneficiaries = _getDefaultBeneficiaries();
    }
    
    final budgetString = prefs.getString('budgets_list');
    if (budgetString != null) {
      final List decoded = jsonDecode(budgetString);
      _budgets = decoded.map((e) => BudgetModel.fromJson(e)).toList();
    } else {
      _budgets = _getDefaultBudgets();
    }
    
    _isBalanceVisible = prefs.getBool('balance_visible') ?? true;
  }

  Future<void> _saveLocalState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('wallet_balance', _balance);
    await prefs.setInt('loyalty_points', _loyaltyPoints);
    await prefs.setBool('kyc_verified', _kycVerified);
    
    final txs = _transactions.map((e) => e.toJson()).toList();
    await prefs.setString('transactions_list', jsonEncode(txs));
    
    final bens = _beneficiaries.map((e) => e.toJson()).toList();
    await prefs.setString('beneficiaries_list', jsonEncode(bens));

    final bgs = _budgets.map((e) => e.toJson()).toList();
    await prefs.setString('budgets_list', jsonEncode(bgs));
  }

  Future<void> _saveLocalPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('balance_visible', _isBalanceVisible);
    await prefs.setString('paystack_account_num', _paystackAccountNumber);
    await prefs.setString('paystack_bank_name', _paystackBankName);
    await prefs.setString('paystack_customer_code', _paystackCustomerCode);
  }

  List<TransactionModel> _getDefaultTransactions() {
    return [
      TransactionModel(
        id: '1',
        title: 'DSTV Subscription',
        subtitle: 'Premium Package',
        amount: -24500.00,
        date: DateTime(2025, 4, 10, 14, 30),
        category: TransactionCategory.bills,
        status: TransactionStatus.success,
        reference: 'CK-100234591',
        provider: 'ClubKonnect',
      ),
      TransactionModel(
        id: '2',
        title: 'Wallet Funding',
        subtitle: 'Bank Transfer',
        amount: 150000.00,
        date: DateTime(2025, 4, 9, 10, 15),
        category: TransactionCategory.wallet,
        status: TransactionStatus.success,
        reference: 'PSTK-582910482',
        provider: 'Paystack',
      ),
      TransactionModel(
        id: '3',
        title: 'MTN Airtime',
        subtitle: '08149204910',
        amount: -5000.00,
        date: DateTime(2025, 4, 8, 18, 45),
        category: TransactionCategory.bills,
        status: TransactionStatus.success,
        reference: 'CK-98201482',
        provider: 'ClubKonnect',
      ),
    ];
  }

  List<BeneficiaryModel> _getDefaultBeneficiaries() {
    return [
      BeneficiaryModel(id: 'b1', name: 'Elizabeth Okoro', accountNumber: '2081928374', bankName: 'Zenith Bank', initials: 'EO'),
      BeneficiaryModel(id: 'b2', name: 'Chidi Nwosu', accountNumber: '0092837482', bankName: 'GTBank', initials: 'CN'),
      BeneficiaryModel(id: 'b3', name: 'Fatima Musa', accountNumber: '3029182736', bankName: 'Access Bank', initials: 'FM'),
      BeneficiaryModel(id: 'b4', name: 'Adekunle Alao', accountNumber: '1092837461', bankName: 'UBA', initials: 'AA'),
    ];
  }

  Future<void> fetchBonusRules() async {
    final uid = _userId;
    if (uid == null) return;
    try {
      final ruleData = await SupabaseService.client
          .from('bonus_unlock_rules')
          .select()
          .eq('profile_id', uid)
          .order('tier_order', ascending: true)
          .order('created_at', ascending: true);

      _bonusRules = (ruleData as List)
          .map((row) => BonusUnlockRuleModel.fromJson(Map<String, dynamic>.from(row)))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('Error fetching bonus_unlock_rules: $e');
    }
  }

  Future<void> markBonusRulesCelebrated(List<String> ruleIds) async {
    if (ruleIds.isEmpty) return;
    final now = DateTime.now();
    _bonusRules = _bonusRules.map((r) {
      if (ruleIds.contains(r.id)) {
        return BonusUnlockRuleModel(
          id: r.id,
          title: r.title,
          bonusGranted: r.bonusGranted,
          ruleType: r.ruleType,
          actionType: r.actionType,
          category: r.category,
          tierOrder: r.tierOrder,
          targetAmount: r.targetAmount,
          currentAmount: r.currentAmount,
          unlockAmount: r.unlockAmount,
          unlockedActual: r.unlockedActual,
          status: r.status,
          completedAt: r.completedAt,
          celebratedAt: now,
          notes: r.notes,
        );
      }
      return r;
    }).toList();
    notifyListeners();
    try {
      await SupabaseService.client.rpc('mark_bonus_rules_celebrated', params: {
        'p_rule_ids': ruleIds,
      });
    } catch (e) {
      debugPrint('mark_bonus_rules_celebrated failed: $e');
    }
  }

  /// Creates a locked budget for a specific service
  Future<bool> createBudget({
    required String title,
    required double amount,
    required String serviceType,
    String? providerName,
    String? target,
    String? variationCode,
    required bool isAutomatic,
    required String frequency,
    double? subscriptionCost,
    DateTime? scheduledAt,
  }) async {
    if (_balance < amount) return false;
    final uid = _userId;
    
    _isSyncing = true;
    notifyListeners();

    final nextRun = scheduledAt ??
        (isAutomatic
            ? (frequency == 'daily'
                ? DateTime.now().add(const Duration(days: 1))
                : frequency == 'weekly'
                ? DateTime.now().add(const Duration(days: 7))
                : frequency == 'one_time'
                ? DateTime.now().add(const Duration(hours: 1))
                : DateTime.now().add(const Duration(days: 30)))
            : null);

    final newBudget = BudgetModel(
      id: _uuid.v4(),
      profileId: uid ?? 'mock-uid',
      title: title,
      amount: amount,
      serviceType: serviceType,
      providerName: providerName,
      target: target,
      variationCode: variationCode,
      isAutomatic: isAutomatic,
      frequency: frequency,
      nextRunDate: nextRun,
      status: 'active',
      subscriptionCost: subscriptionCost,
      createdAt: DateTime.now(),
    );

    if (uid != null) {
      try {
        final res = await SupabaseService.client.rpc('create_locked_budget', params: {
          'p_title': title,
          'p_amount': amount,
          'p_service_type': serviceType,
          'p_provider_name': providerName,
          'p_target': target,
          'p_variation_code': variationCode,
          'p_is_automatic': isAutomatic,
          'p_frequency': frequency,
          'p_next_run_date': nextRun?.toUtc().toIso8601String(),
          'p_subscription_cost': subscriptionCost,
        });

        if (res is Map && res['success'] == true) {
          await _syncWithSupabase();
          _isSyncing = false;
          notifyListeners();
          return true;
        }
        _isSyncing = false;
        notifyListeners();
        return false;
      } catch (e) {
        debugPrint('Failed to create budget in Supabase: $e');
        _isSyncing = false;
        notifyListeners();
        return false;
      }
    }

    // Local Fallback
    _balance -= amount;
    _budgets.insert(0, newBudget);
    final tx = TransactionModel(
      id: _uuid.v4(),
      title: 'Budget Locked: $title',
      subtitle: 'Escrow hold reserved for $serviceType (awaiting execution)',
      amount: -amount,
      date: DateTime.now(),
      category: TransactionCategory.budget,
      status: TransactionStatus.locked,
      reference: 'BGT-LOCK-${_uuid.v4().substring(0, 8).toUpperCase()}',
      provider: 'System',
      vendorReference: newBudget.id,
    );
    _transactions.insert(0, tx);
    await _saveLocalState();
    _isSyncing = false;
    notifyListeners();
    return true;
  }

  /// Cancels or unlocks a budget
  Future<bool> cancelBudget(String budgetId) async {
    final uid = _userId;
    
    _isSyncing = true;
    notifyListeners();

    if (uid != null) {
      try {
        final res = await SupabaseService.client.rpc('cancel_locked_budget', params: {
          'p_budget_id': budgetId,
        });

        if (res is Map && res['success'] == true) {
          await _syncWithSupabase();
          _isSyncing = false;
          notifyListeners();
          return true;
        }
        _isSyncing = false;
        notifyListeners();
        return false;
      } catch (e) {
        debugPrint('Failed to cancel budget in Supabase: $e');
        _isSyncing = false;
        notifyListeners();
        return false;
      }
    }

    // Local Fallback
    final index = _budgets.indexWhere((element) => element.id == budgetId);
    if (index != -1) {
      final b = _budgets[index];
      if (b.status == 'active') {
        final preview = previewBudgetUnlock(b.amount);
        final refund = preview['refund'] ?? b.amount;
        final fee = preview['fee'] ?? 0.0;
        _balance += refund;
        final tx = TransactionModel(
          id: _uuid.v4(),
          title: 'Budget Unlocked: ${b.title}',
          subtitle: fee > 0
              ? 'Refunded ₦$refund (${preview['feePct']}% unlock fee: ₦$fee)'
              : 'Refunded locked budget sum',
          amount: refund,
          date: DateTime.now(),
          category: TransactionCategory.budget,
          status: TransactionStatus.success,
          reference: 'BGT-RFD-${_uuid.v4().substring(0, 8).toUpperCase()}',
          provider: 'System',
          vendorReference: b.id,
        );
        _transactions.insert(0, tx);

        _budgets[index] = BudgetModel(
          id: b.id,
          profileId: b.profileId,
          title: b.title,
          amount: b.amount,
          serviceType: b.serviceType,
          providerName: b.providerName,
          target: b.target,
          variationCode: b.variationCode,
          isAutomatic: b.isAutomatic,
          frequency: b.frequency,
          nextRunDate: b.nextRunDate,
          status: 'cancelled',
          createdAt: b.createdAt,
        );
        await _saveLocalState();
      }
    }
    _isSyncing = false;
    notifyListeners();
    return true;
  }

  /// Completes/spends a budget atomically via server-side RPC.
  Future<bool> completeBudget(String budgetId) async {
    final uid = _userId;

    if (uid != null) {
      try {
        final res = await SupabaseService.client.rpc('complete_locked_budget', params: {
          'p_budget_id': budgetId,
        });
        if (res is Map && res['success'] == true) {
          await _syncWithSupabase();
          notifyListeners();
          return true;
        }
        return false;
      } catch (e) {
        debugPrint('Failed to complete budget via RPC: $e');
        return false;
      }
    }

    // Local Fallback
    final index = _budgets.indexWhere((element) => element.id == budgetId);
    if (index != -1) {
      final b = _budgets[index];
      _budgets[index] = BudgetModel(
        id: b.id,
        profileId: b.profileId,
        title: b.title,
        amount: b.amount,
        serviceType: b.serviceType,
        providerName: b.providerName,
        target: b.target,
        variationCode: b.variationCode,
        isAutomatic: b.isAutomatic,
        frequency: b.frequency,
        nextRunDate: b.nextRunDate,
        status: 'completed',
        createdAt: b.createdAt,
      );
      await _saveLocalState();
    }
    notifyListeners();
    return true;
  }

  /// Deducts package cost from the budget balance, completing the budget if it runs out
  Future<bool> deductFromBudget(String budgetId, double deductAmount) async {
    final uid = _userId;
    final index = _budgets.indexWhere((b) => b.id == budgetId);
    if (index == -1) return false;
    
    final budget = _budgets[index];
    final double remaining = budget.amount - deductAmount;
    final double newAmount = remaining < 0.0 ? 0.0 : remaining;
    final String newStatus = newAmount <= 0.0 ? 'completed' : 'active';

    if (uid != null) {
      try {
        final res = await SupabaseService.client.rpc('deduct_locked_budget', params: {
          'p_budget_id': budgetId,
          'p_amount': deductAmount,
        });
        if (res is Map && res['success'] == true) {
          await _syncWithSupabase();
          notifyListeners();
          return true;
        }
        return false;
      } catch (e) {
        debugPrint('Failed to deduct from budget via RPC: $e');
        return false;
      }
    }

    // Local Fallback
    _budgets[index] = BudgetModel(
      id: budget.id,
      profileId: budget.profileId,
      title: budget.title,
      amount: newAmount,
      serviceType: budget.serviceType,
      providerName: budget.providerName,
      target: budget.target,
      variationCode: budget.variationCode,
      isAutomatic: budget.isAutomatic,
      frequency: budget.frequency,
      nextRunDate: budget.nextRunDate,
      status: newStatus,
      subscriptionCost: budget.subscriptionCost,
      createdAt: budget.createdAt,
    );
    await _saveLocalState();
    notifyListeners();
    return true;
  }

  /// Automatically parses details of a successful transaction and checks if there is a matching
  /// active budget. If a matching budget is found, deducts the cost from the budget's locked pool.
  Future<void> _checkAndDeductFromMatchingBudget({
    required String serviceName,
    required String billDetails,
    required double amount,
  }) async {
    try {
      // 1. Determine Service Type
      String serviceType = 'Bills';
      final sLower = serviceName.toLowerCase();
      if (sLower.contains('airtime')) {
        serviceType = 'Airtime';
      } else if (sLower.contains('data')) {
        serviceType = 'Data';
      } else if (sLower.contains('electric') || sLower.contains('power') || sLower.contains('meter')) {
        serviceType = 'Electricity';
      } else if (sLower.contains('dstv') || sLower.contains('gotv') || sLower.contains('startimes') || sLower.contains('showmax') || sLower.contains('cable') || sLower.contains('tv')) {
        serviceType = 'Cable TV';
      } else if (sLower.contains('bet') || sLower.contains('sporty')) {
        serviceType = 'Betting';
      } else if (sLower.contains('waec')) {
        serviceType = 'WAEC';
      } else if (sLower.contains('jamb')) {
        serviceType = 'JAMB';
      }

      // 2. Parse Target Number/Meter/Smartcard from details
      String target = '';
      final RegExp targetReg = RegExp(
        r'(?:for|smartcard|meter|id|number|:\s*)\s*([a-zA-Z0-9\-+]+)$',
        caseSensitive: false,
      );
      final match = targetReg.firstMatch(billDetails);
      if (match != null && match.groupCount >= 1) {
        target = match.group(1) ?? '';
      } else {
        // Fallback: search for any sequence of 5+ digits
        final RegExp digitReg = RegExp(r'\d{5,}');
        final allDigits = digitReg.allMatches(billDetails).map((m) => m.group(0)).toList();
        if (allDigits.isNotEmpty) {
          target = allDigits.last ?? '';
        }
      }

      final cleanTarget = target.replaceAll(RegExp(r'[\s\-+]'), '');
      if (cleanTarget.isEmpty) return;

      // 3. Find matching active budget
      final matchedIndex = _budgets.indexWhere((b) {
        if (b.status != 'active') return false;

        final bServiceMatch = b.serviceType.toLowerCase() == serviceType.toLowerCase();
        if (!bServiceMatch) return false;

        if (b.target != null && b.target!.isNotEmpty) {
          final cleanBTarget = b.target!.replaceAll(RegExp(r'[\s\-+]'), '');
          return cleanBTarget == cleanTarget;
        }

        return false;
      });

      if (matchedIndex != -1) {
        final budget = _budgets[matchedIndex];
        debugPrint('Budgeting: auto-detected matching budget "${budget.title}" (ID: ${budget.id}). Deducting ₦$amount');
        await deductFromBudget(budget.id, amount);
      }
    } catch (e) {
      debugPrint('Budgeting: error matching and deducting from budget: $e');
    }
  }

  List<BudgetModel> _getDefaultBudgets() {
    return [
      BudgetModel(
        id: 'bg-1',
        profileId: 'mock-uid',
        title: 'Monthly DSTV Budget',
        amount: 10500.0,
        serviceType: 'Cable TV',
        providerName: 'DSTV',
        target: '1029384756',
        variationCode: 'dstv-compact',
        isAutomatic: true,
        frequency: 'monthly',
        nextRunDate: DateTime.now().add(const Duration(days: 12)),
        status: 'active',
        createdAt: DateTime.now().subtract(const Duration(days: 18)),
      ),
      BudgetModel(
        id: 'bg-2',
        profileId: 'mock-uid',
        title: 'Weekly Betting Reserve',
        amount: 2000.0,
        serviceType: 'Betting',
        providerName: 'BetKing',
        target: '57025731',
        isAutomatic: false,
        frequency: 'weekly',
        status: 'active',
        createdAt: DateTime.now().subtract(const Duration(days: 2)),
      ),
    ];
  }
}
