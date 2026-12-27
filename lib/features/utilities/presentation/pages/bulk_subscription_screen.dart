import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/coachmark_modal.dart';
import 'package:mspay/core/presentation/widgets/hot_deals_inline_section.dart';
import 'package:mspay/core/presentation/widgets/package_picker_sheet.dart';
import 'package:mspay/core/presentation/widgets/transaction_security_gate.dart';
import 'package:mspay/core/services/pricing_service.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/network_prefix_utils.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';
import 'package:mspay/features/utilities/presentation/widgets/bulk_csv_import_sheet.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/presentation/pages/fund_wallet_screen.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';

class _ProviderOption {
  final String code;
  final String label;
  const _ProviderOption(this.code, this.label);
}

class _BulkReceiver {
  final String id;
  final String listId;
  final String identifier;
  final String label;
  final String? meterType;

  const _BulkReceiver({
    required this.id,
    required this.listId,
    required this.identifier,
    required this.label,
    this.meterType,
  });

  factory _BulkReceiver.fromJson(Map<String, dynamic> json) => _BulkReceiver(
        id: json['id'].toString(),
        listId: json['list_id'].toString(),
        identifier: json['identifier'].toString(),
        label: (json['label'] ?? '').toString(),
        meterType: json['meter_type']?.toString(),
      );
}

class _BulkReceiverList {
  final String id;
  final String name;
  final String serviceType;
  final String providerCode;
  final String providerName;
  final List<_BulkReceiver> receivers;

  const _BulkReceiverList({
    required this.id,
    required this.name,
    required this.serviceType,
    required this.providerCode,
    required this.providerName,
    this.receivers = const [],
  });

  _BulkReceiverList copyWith({String? name, List<_BulkReceiver>? receivers}) =>
      _BulkReceiverList(
        id: id,
        name: name ?? this.name,
        serviceType: serviceType,
        providerCode: providerCode,
        providerName: providerName,
        receivers: receivers ?? this.receivers,
      );
}

class _ScheduledBulkSub {
  final String id;
  final String listId;
  final String? budgetId;
  final String title;
  final String serviceType;
  final String providerCode;
  final String? packageName;
  final double unitAmount;
  final String frequency;
  final DateTime nextRunDate;
  final String status;
  final String? lastError;

  const _ScheduledBulkSub({
    required this.id,
    required this.listId,
    this.budgetId,
    required this.title,
    required this.serviceType,
    required this.providerCode,
    this.packageName,
    required this.unitAmount,
    required this.frequency,
    required this.nextRunDate,
    required this.status,
    this.lastError,
  });

  factory _ScheduledBulkSub.fromJson(Map<String, dynamic> json) => _ScheduledBulkSub(
        id: json['id'].toString(),
        listId: json['list_id'].toString(),
        budgetId: json['budget_id']?.toString(),
        title: json['title'].toString(),
        serviceType: json['service_type'].toString(),
        providerCode: json['provider_code'].toString(),
        packageName: json['package_name']?.toString(),
        unitAmount: (json['unit_amount'] as num).toDouble(),
        frequency: json['frequency'].toString(),
        nextRunDate: DateTime.parse(json['next_run_date'].toString()).toLocal(),
        status: json['status'].toString(),
        lastError: json['last_error']?.toString(),
      );
}

enum _RowExecState { idle, processing, success, pending, failed }

class _ExecutionRow {
  final _BulkReceiver receiver;
  _RowExecState state = _RowExecState.idle;
  String message = 'Waiting to start';

  _ExecutionRow({required this.receiver});
}

class _ServiceMeta {
  final String name;
  final IconData icon;
  final Color color;
  final bool hasPackages;
  final bool isPhoneCarrierLocked;
  final String receiverLabel;
  final String receiverHint;

  const _ServiceMeta({
    required this.name,
    required this.icon,
    required this.color,
    required this.hasPackages,
    required this.isPhoneCarrierLocked,
    required this.receiverLabel,
    required this.receiverHint,
  });
}

class BulkSubscriptionScreen extends StatefulWidget {
  final bool autoStartTour;
  final String? initialServiceType;
  final String? initialListId;
  final bool? initialScheduleEnabled;

  const BulkSubscriptionScreen({
    super.key,
    this.autoStartTour = true,
    this.initialServiceType,
    this.initialListId,
    this.initialScheduleEnabled,
  });

  @override
  State<BulkSubscriptionScreen> createState() => _BulkSubscriptionScreenState();
}

class _BulkSubscriptionScreenState extends State<BulkSubscriptionScreen> {
  static const List<_ServiceMeta> _services = [
    _ServiceMeta(name: 'Airtime', icon: LucideIcons.smartphone, color: Color(0xFF16A34A), hasPackages: false, isPhoneCarrierLocked: true, receiverLabel: 'Phone Number', receiverHint: 'e.g. 08031234567'),
    _ServiceMeta(name: 'Data', icon: LucideIcons.barChart2, color: Color(0xFF2563EB), hasPackages: true, isPhoneCarrierLocked: true, receiverLabel: 'Phone Number', receiverHint: 'e.g. 08031234567'),
    _ServiceMeta(name: 'Electricity', icon: LucideIcons.zap, color: Color(0xFFD97706), hasPackages: false, isPhoneCarrierLocked: false, receiverLabel: 'Meter Number', receiverHint: 'e.g. 45012345678'),
    _ServiceMeta(name: 'Cable TV', icon: LucideIcons.tv, color: Color(0xFFDC2626), hasPackages: true, isPhoneCarrierLocked: false, receiverLabel: 'Smartcard / IUC', receiverHint: 'e.g. 1029384756'),
    _ServiceMeta(name: 'Betting', icon: LucideIcons.gamepad2, color: Color(0xFF7C3AED), hasPackages: false, isPhoneCarrierLocked: false, receiverLabel: 'Customer / User ID', receiverHint: 'e.g. 57025731'),
    _ServiceMeta(name: 'Smile', icon: LucideIcons.wifi, color: Color(0xFF0D9488), hasPackages: true, isPhoneCarrierLocked: false, receiverLabel: 'Smile Account / Phone', receiverHint: 'e.g. 07020001234'),
    _ServiceMeta(name: 'WAEC', icon: LucideIcons.graduationCap, color: Color(0xFF0891B2), hasPackages: true, isPhoneCarrierLocked: false, receiverLabel: 'Recipient Phone', receiverHint: 'e.g. 08031234567'),
    _ServiceMeta(name: 'JAMB', icon: LucideIcons.award, color: Color(0xFFEA580C), hasPackages: true, isPhoneCarrierLocked: false, receiverLabel: 'JAMB Profile ID', receiverHint: 'e.g. 0123456789'),
  ];

  static const Map<String, List<_ProviderOption>> _providersByService = {
    'Airtime': [
      _ProviderOption('mtn', 'MTN'),
      _ProviderOption('airtel', 'Airtel'),
      _ProviderOption('glo', 'Glo'),
      _ProviderOption('9mobile', '9mobile'),
    ],
    'Data': [
      _ProviderOption('mtn', 'MTN'),
      _ProviderOption('airtel', 'Airtel'),
      _ProviderOption('glo', 'Glo'),
      _ProviderOption('9mobile', '9mobile'),
    ],
    'Electricity': [
      _ProviderOption('abuja-electric', 'AEDC — Abuja Electric'),
      _ProviderOption('ikeja-electric', 'IKEDC — Ikeja Electric'),
      _ProviderOption('eko-electric', 'EKEDC — Eko Electric'),
      _ProviderOption('ibadan-electric', 'IBEDC — Ibadan Electric'),
      _ProviderOption('kano-electric', 'KEDCO — Kano Electric'),
      _ProviderOption('port-harcourt', 'PHED — Port Harcourt Electric'),
      _ProviderOption('jos-electric', 'JED — Jos Electric'),
      _ProviderOption('kaduna-electric', 'KAEDCO — Kaduna Electric'),
      _ProviderOption('enugu-electric', 'EEDC — Enugu Electric'),
      _ProviderOption('benin-electric', 'BEDC — Benin Electric'),
      _ProviderOption('yola-electric', 'YEDC — Yola Electric'),
      _ProviderOption('aba-electric', 'ABA Electric'),
    ],
    'Cable TV': [
      _ProviderOption('dstv', 'DStv'),
      _ProviderOption('gotv', 'GOtv'),
      _ProviderOption('startimes', 'StarTimes'),
    ],
    'Betting': [
      _ProviderOption('sportybet', 'SportyBet'),
      _ProviderOption('betking', 'BetKing'),
      _ProviderOption('1xbet', '1xBet'),
      _ProviderOption('betway', 'Betway'),
      _ProviderOption('nairabet', 'NairaBet'),
      _ProviderOption('merrybet', 'MerryBet'),
      _ProviderOption('bangbet', 'BangBet'),
      _ProviderOption('naijabet', 'NaijaBet'),
      _ProviderOption('betland', 'BetLand'),
    ],
    'Smile': [
      _ProviderOption('smile-direct', 'Smile Direct'),
    ],
    'WAEC': [
      _ProviderOption('waec', 'WAEC'),
    ],
    'JAMB': [
      _ProviderOption('jamb', 'JAMB'),
    ],
  };

  static const Map<String, List<Map<String, dynamic>>> _fallbackPackages = {
    'mtn': [
      {'name': 'MTN 500MB SME', 'amount': 150.0, 'base_amount': 150.0, 'code': '500', 'data_type': 'SME'},
      {'name': 'MTN 1GB Daily Plan', 'amount': 350.0, 'base_amount': 350.0, 'code': '1000', 'data_type': 'DIRECT'},
      {'name': 'MTN 2GB SME', 'amount': 600.0, 'base_amount': 600.0, 'code': '2000', 'data_type': 'SME'},
    ],
    'airtel': [
      {'name': 'Airtel 1GB Daily Plan', 'amount': 350.0, 'base_amount': 350.0, 'code': 'airtel-1gb', 'data_type': 'DIRECT'},
      {'name': 'Airtel 1.5GB Monthly', 'amount': 1000.0, 'base_amount': 1000.0, 'code': 'airtel-1000', 'data_type': 'DIRECT'},
    ],
    'glo': [
      {'name': 'Glo 1GB Plan', 'amount': 350.0, 'base_amount': 350.0, 'code': 'glo-1gb', 'data_type': 'SME'},
      {'name': 'Glo 2.9GB Monthly', 'amount': 1000.0, 'base_amount': 1000.0, 'code': 'glo-1000', 'data_type': 'DIRECT'},
    ],
    '9mobile': [
      {'name': '9mobile 1GB Plan', 'amount': 350.0, 'base_amount': 350.0, 'code': '9mobile-1gb', 'data_type': 'SME'},
    ],
    'dstv': [
      {'name': 'DStv Padi', 'amount': 2500.0, 'base_amount': 2500.0, 'code': 'dstv-padi'},
      {'name': 'DStv Yanga', 'amount': 3500.0, 'base_amount': 3500.0, 'code': 'dstv-yanga'},
      {'name': 'DStv Confam', 'amount': 6200.0, 'base_amount': 6200.0, 'code': 'dstv-confam'},
    ],
    'gotv': [
      {'name': 'GOtv Jinja', 'amount': 2250.0, 'base_amount': 2250.0, 'code': 'gotv-jinja'},
      {'name': 'GOtv Jolli', 'amount': 3300.0, 'base_amount': 3300.0, 'code': 'gotv-jolli'},
    ],
    'startimes': [
      {'name': 'StarTimes Nova', 'amount': 1200.0, 'base_amount': 1200.0, 'code': 'nova'},
      {'name': 'StarTimes Basic', 'amount': 2600.0, 'base_amount': 2600.0, 'code': 'basic'},
    ],
    'waec': [
      {'name': 'WAEC Result Checker PIN', 'amount': 3200.0, 'base_amount': 3200.0, 'code': 'waecdirect'},
      {'name': 'WAEC Registration PIN', 'amount': 18000.0, 'base_amount': 18000.0, 'code': 'waec-registration'},
    ],
    'jamb': [
      {'name': 'JAMB UTME PIN (No Mock)', 'amount': 6200.0, 'base_amount': 6200.0, 'code': 'utme-no-mock'},
      {'name': 'JAMB UTME PIN (With Mock)', 'amount': 7700.0, 'base_amount': 7700.0, 'code': 'utme-mock'},
    ],
  };

  final _amountController = TextEditingController(text: '100');
  final _scheduleTitleController = TextEditingController();

  final GlobalKey _serviceKey = GlobalKey();
  final GlobalKey _providerKey = GlobalKey();
  final GlobalKey _packageKey = GlobalKey();
  final GlobalKey _listKey = GlobalKey();
  final GlobalKey _actionsKey = GlobalKey();
  final GlobalKey _execKey = GlobalKey();
  Timer? _tourTimer;
  bool _bulkTourActive = false;

  String _serviceType = 'Airtime';
  String _providerCode = 'mtn';
  String _electricityType = 'prepaid';
  Map<String, dynamic>? _selectedPackage;
  List<Map<String, dynamic>> _packages = [];
  bool _isLoadingPackages = false;

  List<_BulkReceiverList> _allLists = [];
  List<_ScheduledBulkSub> _scheduledSubs = [];
  String? _selectedListId;
  bool _isLoadingLists = false;
  bool _airtimeAllNetworks = true;
  bool _networkFilterConfirmed = false;
  bool _showExcludedPreview = false;

  bool _scheduleEnabled = false;
  String _scheduleFrequency = 'monthly';
  DateTime _scheduleDate = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _scheduleTime = const TimeOfDay(hour: 9, minute: 0);
  bool _isScheduling = false;

  bool _isExecuting = false;
  List<_ExecutionRow> _executionRows = [];

  Timer? _draftSaveTimer;
  bool _draftLoaded = false;
  bool _hasUserEdited = false;
  bool _draftCleared = false;
  bool _hasRestoredDraft = false;
  DateTime? _draftUpdatedAt;

  String get _draftStorageKey {
    final uid = SupabaseService.client.auth.currentUser?.id ?? 'guest';
    return 'bulk_sub_draft_$uid';
  }

  @override
  void initState() {
    super.initState();
    PricingService.init();
    unawaited(_restoreDraftAndLoad());
    if (widget.autoStartTour) {
      _tourTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) _showBulkTour(forceShow: false, startIndex: 0);
      });
    }
  }

  @override
  void dispose() {
    _tourTimer?.cancel();
    if (CoachmarkModal.activeTipId == 'bulk_sub_tour') {
      CoachmarkModal.dismissActive(markSessionDismissed: false);
    }
    _draftSaveTimer?.cancel();
    if (_draftLoaded && _hasUserEdited && !_draftCleared) {
      unawaited(_writeDraftNow());
    }
    _amountController.dispose();
    _scheduleTitleController.dispose();
    super.dispose();
  }

  void _showBulkTour({bool forceShow = false, int startIndex = 0}) {
    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (!isCurrent) return;
    _bulkTourActive = true;
    CoachmarkModal.showTour(
      context,
      tipId: 'bulk_sub_tour',
      forceShow: forceShow,
      startIndex: startIndex,
      steps: [
        CoachmarkStep(
          targetKey: _serviceKey,
          title: context.trRead('bulk_tour_1_title'),
          message: context.trRead('bulk_tour_1_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.bottom,
        ),
        CoachmarkStep(
          targetKey: _providerKey,
          title: context.trRead('bulk_tour_2_title'),
          message: context.trRead('bulk_tour_2_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.bottom,
        ),
        CoachmarkStep(
          targetKey: _packageKey,
          title: context.trRead('bulk_tour_3_title'),
          message: context.trRead('bulk_tour_3_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.bottom,
        ),
        CoachmarkStep(
          targetKey: _listKey,
          title: context.trRead('bulk_tour_4_title'),
          message: context.trRead('bulk_tour_4_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.top,
        ),
        CoachmarkStep(
          targetKey: _actionsKey,
          title: context.trRead('bulk_tour_5_title'),
          message: context.trRead('bulk_tour_5_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.top,
        ),
        CoachmarkStep(
          targetKey: _execKey,
          title: context.trRead('bulk_tour_6_title'),
          message: context.trRead('bulk_tour_6_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.top,
        ),
      ],
    );
  }

  void _resumeBulkTourAt(int stepIndex) {
    if (!mounted || !_bulkTourActive) return;
    _tourTimer?.cancel();
    _tourTimer = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      final dismissed = await CoachmarkModal.isPermanentlyDismissed('bulk_sub_tour');
      if (!dismissed && mounted) {
        _showBulkTour(forceShow: true, startIndex: stepIndex);
      }
    });
  }

  _ServiceMeta get _serviceMeta =>
      _services.firstWhere((s) => s.name == _serviceType, orElse: () => _services.first);

  List<_ProviderOption> get _currentProviders =>
      _providersByService[_serviceType] ?? _providersByService['Airtime']!;

  String get _currentProviderName => _currentProviders
      .firstWhere((p) => p.code == _providerCode, orElse: () => _currentProviders.first)
      .label;

  bool get _isPhoneSharedMode => _serviceType == 'Airtime' || _serviceType == 'Data';

  /// Airtime and Data share reusable phone lists across carriers.
  List<_BulkReceiverList> get _matchingLists {
    if (_isPhoneSharedMode) {
      return _allLists
          .where((l) => l.serviceType == 'Airtime' || l.serviceType == 'Data')
          .toList();
    }
    return _allLists
        .where((l) => l.serviceType == _serviceType && l.providerCode == _providerCode)
        .toList();
  }

  /// Active carrier filter applied to the selected list (`null` = auto-route all networks).
  String? get _effectiveFilterCarrier {
    if (_serviceType == 'Data') {
      return NetworkPrefixUtils.normalizeProviderCode(_providerCode);
    }
    if (_serviceType == 'Airtime' && !_airtimeAllNetworks) {
      return NetworkPrefixUtils.normalizeProviderCode(_providerCode);
    }
    return null;
  }

  bool _receiverMatchesFilter(_BulkReceiver r) {
    if (!_isPhoneSharedMode) return true;
    final detected = NetworkPrefixUtils.detectNetworkCode(r.identifier);
    if (detected == null) return false;
    final filter = _effectiveFilterCarrier;
    return filter == null || detected == filter;
  }

  List<_BulkReceiver> _eligibleForList(_BulkReceiverList? list) {
    if (list == null) return const [];
    if (!_isPhoneSharedMode) return list.receivers;
    return list.receivers.where(_receiverMatchesFilter).toList();
  }

  List<_BulkReceiver> _excludedForList(_BulkReceiverList? list) {
    if (list == null || !_isPhoneSharedMode) return const [];
    return list.receivers.where((r) => !_receiverMatchesFilter(r)).toList();
  }

  Map<String, int> _networkCountsForList(_BulkReceiverList? list) {
    final counts = <String, int>{};
    if (list == null || !_isPhoneSharedMode) return counts;
    for (final r in list.receivers) {
      final net = NetworkPrefixUtils.detectNetworkCode(r.identifier) ?? 'unknown';
      counts[net] = (counts[net] ?? 0) + 1;
    }
    return counts;
  }

  _BulkReceiverList? get _selectedList {
    final matches = _matchingLists;
    if (matches.isEmpty) return null;
    if (_selectedListId != null) {
      for (final l in matches) {
        if (l.id == _selectedListId) return l;
      }
    }
    return matches.first;
  }

  double get _unitBaseAmount {
    if (_serviceMeta.hasPackages) {
      return (_selectedPackage?['base_amount'] as num?)?.toDouble() ??
          (_selectedPackage?['amount'] as num?)?.toDouble() ??
          0.0;
    }
    return double.tryParse(_amountController.text.replaceAll(',', '').trim()) ?? 0.0;
  }

  double get _unitAmount {
    if (_serviceMeta.hasPackages) {
      return (_selectedPackage?['amount'] as num?)?.toDouble() ?? 0.0;
    }
    final raw = double.tryParse(_amountController.text.replaceAll(',', '').trim()) ?? 0.0;
    if (raw <= 0) return 0.0;
    return PricingService.resolve(
      basePrice: raw,
      serviceType: _serviceType,
      serviceId: _providerCode,
      packageCode: _serviceType == 'Electricity' ? _electricityType : '*',
    ).finalPrice;
  }

  double get _unitCashback {
    if (_serviceMeta.hasPackages) {
      return (_selectedPackage?['cashback_amount'] as num?)?.toDouble() ?? 0.0;
    }
    return PricingService.resolve(
      basePrice: _unitBaseAmount,
      serviceType: _serviceType,
      serviceId: _providerCode,
      packageCode: _serviceType == 'Electricity' ? _electricityType : '*',
    ).cashbackAmount;
  }

  String get _packageDisplayLabel {
    if (_serviceMeta.hasPackages) {
      return _selectedPackage?['name']?.toString() ?? 'Select a package';
    }
    if (_serviceType == 'Electricity') {
      return '${CurrencyFormatter.format(_unitAmount)} ${_electricityType.toUpperCase()}';
    }
    return '${CurrencyFormatter.format(_unitAmount)} $_serviceType';
  }

  DateTime get _combinedScheduleDateTime => DateTime(
        _scheduleDate.year,
        _scheduleDate.month,
        _scheduleDate.day,
        _scheduleTime.hour,
        _scheduleTime.minute,
      );

  Future<void> _restoreDraftAndLoad() async {
    String? preferredPackageCode;
    bool shouldFetchPackages = false;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_draftStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final savedService = decoded['service_type']?.toString();
          final validService = savedService != null && _services.any((s) => s.name == savedService)
              ? savedService
              : 'Airtime';
          final providersForService = _providersByService[validService] ?? _providersByService['Airtime']!;
          final savedProvider = decoded['provider_code']?.toString();
          final validProvider = savedProvider != null && providersForService.any((p) => p.code == savedProvider)
              ? savedProvider
              : providersForService.first.code;

          final savedMeter = decoded['electricity_type']?.toString();
          final validMeter = (savedMeter == 'prepaid' || savedMeter == 'postpaid') ? savedMeter! : 'prepaid';
          final savedAmount = decoded['amount_text']?.toString();
          final savedTitle = decoded['schedule_title']?.toString() ?? '';
          final savedPkg = decoded['selected_package'] is Map
              ? Map<String, dynamic>.from(decoded['selected_package'] as Map)
              : null;
          final savedListId = decoded['selected_list_id']?.toString();
          final savedFreq = decoded['schedule_frequency']?.toString();
          const validFreqs = {'one_time', 'daily', 'weekly', 'monthly'};
          final parsedDate = DateTime.tryParse(decoded['schedule_date']?.toString() ?? '');
          final savedHour = (decoded['schedule_hour'] as num?)?.toInt();
          final savedMinute = (decoded['schedule_minute'] as num?)?.toInt();
          final parsedUpdated = DateTime.tryParse(decoded['updated_at']?.toString() ?? '');

          if (mounted) {
            setState(() {
              _serviceType = validService;
              _providerCode = validProvider;
              _electricityType = validMeter;
              if (savedAmount != null) {
                _amountController.text = savedAmount;
              }
              _scheduleTitleController.text = savedTitle;
              _selectedPackage = savedPkg;
              _selectedListId = (savedListId != null && savedListId.isNotEmpty) ? savedListId : null;
              _scheduleEnabled = decoded['schedule_enabled'] == true;
              _scheduleFrequency = (savedFreq != null && validFreqs.contains(savedFreq)) ? savedFreq : 'monthly';
              if (parsedDate != null) {
                _scheduleDate = parsedDate;
              }
              if (savedHour != null && savedMinute != null) {
                _scheduleTime = TimeOfDay(
                  hour: savedHour.clamp(0, 23),
                  minute: savedMinute.clamp(0, 59),
                );
              }
              _hasRestoredDraft = true;
              _draftUpdatedAt = parsedUpdated;
              _draftLoaded = true;
            });
            preferredPackageCode = savedPkg?['code']?.toString();
            shouldFetchPackages = _serviceMeta.hasPackages;
          }
        }
      }
    } catch (e) {
      debugPrint('Failed to restore bulk subscription draft: $e');
    } finally {
      if (mounted && !_draftLoaded) {
        setState(() => _draftLoaded = true);
      }
    }

    // Apply explicit navigation pre-selection (e.g. from Company Console Beneficiaries tab)
    if (mounted && (widget.initialServiceType != null || widget.initialListId != null || widget.initialScheduleEnabled != null)) {
      final wantedService = widget.initialServiceType;
      final validSvc = wantedService != null && _services.any((s) => s.name == wantedService)
          ? wantedService
          : _serviceType;
      final providersForSvc = _providersByService[validSvc] ?? _providersByService['Airtime']!;
      setState(() {
        _serviceType = validSvc;
        if (!providersForSvc.any((p) => p.code == _providerCode)) {
          _providerCode = providersForSvc.first.code;
        }
        if (widget.initialListId != null && widget.initialListId!.isNotEmpty) {
          _selectedListId = widget.initialListId;
        }
        if (widget.initialScheduleEnabled != null) {
          _scheduleEnabled = widget.initialScheduleEnabled!;
        }
      });
      shouldFetchPackages = _serviceMeta.hasPackages;
    }

    if (shouldFetchPackages && mounted) {
      unawaited(_fetchPackages(preferredCode: preferredPackageCode));
    }
    if (mounted) {
      await _loadData();
    }
  }

  void _scheduleDraftSave({bool immediate = false}) {
    if (!_draftLoaded) return;
    _hasUserEdited = true;
    _draftCleared = false;
    _draftSaveTimer?.cancel();
    if (immediate) {
      unawaited(_writeDraftNow());
    } else {
      _draftSaveTimer = Timer(const Duration(milliseconds: 250), () {
        unawaited(_writeDraftNow());
      });
    }
  }

  Future<void> _writeDraftNow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final payload = <String, dynamic>{
        'service_type': _serviceType,
        'provider_code': _providerCode,
        'electricity_type': _electricityType,
        'amount_text': _amountController.text,
        'selected_package': _selectedPackage,
        'selected_list_id': _selectedListId,
        'schedule_enabled': _scheduleEnabled,
        'schedule_frequency': _scheduleFrequency,
        'schedule_title': _scheduleTitleController.text,
        'schedule_date': _scheduleDate.toIso8601String(),
        'schedule_hour': _scheduleTime.hour,
        'schedule_minute': _scheduleTime.minute,
        'updated_at': now.toIso8601String(),
      };
      await prefs.setString(_draftStorageKey, jsonEncode(payload));
      _draftUpdatedAt = now;
    } catch (e) {
      debugPrint('Failed to persist bulk subscription draft: $e');
    }
  }

  Future<void> _clearDraft({bool resetForm = false}) async {
    _draftSaveTimer?.cancel();
    _draftCleared = true;
    _hasUserEdited = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftStorageKey);
    } catch (e) {
      debugPrint('Failed to clear bulk subscription draft: $e');
    }
    if (!mounted) return;
    setState(() {
      _hasRestoredDraft = false;
      _draftUpdatedAt = null;
      if (resetForm) {
        _serviceType = 'Airtime';
        _providerCode = 'mtn';
        _electricityType = 'prepaid';
        _selectedPackage = null;
        _packages = [];
        _amountController.text = '100';
        _scheduleTitleController.clear();
        _scheduleEnabled = false;
        _scheduleFrequency = 'monthly';
        _scheduleDate = DateTime.now().add(const Duration(days: 1));
        _scheduleTime = const TimeOfDay(hour: 9, minute: 0);
        _executionRows = [];
        _selectedListId = null;
        _ensureSelectedListMatches();
      }
    });
    if (resetForm) {
      _showSnack('Draft cleared.');
    }
  }

  Future<void> _loadData() async {
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return;

    setState(() => _isLoadingLists = true);
    try {
      await PricingService.refresh();
      final listRes = await SupabaseService.client
          .from('bulk_receiver_lists')
          .select()
          .eq('profile_id', user.id)
          .order('created_at', ascending: false);

      final recvRes = await SupabaseService.client
          .from('bulk_receivers')
          .select()
          .eq('profile_id', user.id)
          .order('created_at', ascending: true);

      final schedRes = await SupabaseService.client
          .from('scheduled_bulk_subscriptions')
          .select()
          .eq('profile_id', user.id)
          .eq('status', 'active')
          .order('next_run_date', ascending: true);

      final receiversByList = <String, List<_BulkReceiver>>{};
      for (final row in List<Map<String, dynamic>>.from(recvRes as List)) {
        final r = _BulkReceiver.fromJson(row);
        receiversByList.putIfAbsent(r.listId, () => []).add(r);
      }

      final loadedLists = List<Map<String, dynamic>>.from(listRes as List)
          .map((row) => _BulkReceiverList(
                id: row['id'].toString(),
                name: row['name'].toString(),
                serviceType: row['service_type'].toString(),
                providerCode: row['provider_code'].toString(),
                providerName: row['provider_name'].toString(),
                receivers: receiversByList[row['id'].toString()] ?? [],
              ))
          .toList();

      final loadedSched = List<Map<String, dynamic>>.from(schedRes as List)
          .map(_ScheduledBulkSub.fromJson)
          .toList();

      if (mounted) {
        setState(() {
          _allLists = loadedLists;
          _scheduledSubs = loadedSched;
          _ensureSelectedListMatches();
        });
      }
    } catch (e) {
      debugPrint('Failed to load bulk subscription lists: $e');
      if (mounted) _showSnack('Could not load saved receiver lists: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isLoadingLists = false);
    }
  }

  void _ensureSelectedListMatches() {
    final matches = _matchingLists;
    if (matches.isEmpty) {
      _selectedListId = null;
    } else if (_selectedListId == null || !matches.any((l) => l.id == _selectedListId)) {
      _selectedListId = matches.first.id;
    }
  }

  void _onServiceChanged(String newService) {
    if (_serviceType == newService) return;
    setState(() {
      _serviceType = newService;
      _providerCode = _currentProviders.first.code;
      _selectedPackage = null;
      _packages = [];
      _executionRows = [];
      _networkFilterConfirmed = false;
      _showExcludedPreview = false;
      if (newService == 'Airtime') {
        _amountController.text = '100';
      } else if (newService == 'Electricity' || newService == 'Betting') {
        _amountController.text = '1000';
      } else {
        _amountController.clear();
      }
      _ensureSelectedListMatches();
    });
    _scheduleDraftSave(immediate: true);
    if (_serviceMeta.hasPackages) {
      _fetchPackages();
    }
    CoachmarkModal.advanceActive(onlyIfTipId: 'bulk_sub_tour');
  }

  void _onProviderChanged(String newProviderCode) {
    if (_providerCode == newProviderCode) return;
    setState(() {
      _providerCode = newProviderCode;
      _selectedPackage = null;
      _packages = [];
      _executionRows = [];
      _networkFilterConfirmed = false;
      _showExcludedPreview = false;
      _ensureSelectedListMatches();
    });
    _scheduleDraftSave(immediate: true);
    if (_serviceMeta.hasPackages) {
      _fetchPackages();
    }
    CoachmarkModal.advanceActive(onlyIfTipId: 'bulk_sub_tour');
  }

  List<Map<String, dynamic>> _applyPricingToList(List<Map<String, dynamic>> raw, String serviceType, String providerCode) {
    return raw.map((pkg) {
      final base = (pkg['base_amount'] as num?)?.toDouble() ?? (pkg['amount'] as num?)?.toDouble() ?? 0.0;
      final code = (pkg['code'] ?? pkg['variation_code'] ?? '').toString();
      final resolved = PricingService.resolve(
        basePrice: base,
        serviceType: serviceType,
        serviceId: providerCode,
        packageCode: code,
      );
      return {
        'name': pkg['name'].toString(),
        'code': code,
        'base_amount': base,
        'amount': resolved.finalPrice,
        'cashback_amount': resolved.cashbackAmount,
        'data_type': (pkg['data_type'] ?? '').toString(),
      };
    }).toList();
  }

  Future<void> _fetchPackages({String? preferredCode}) async {
    final targetService = _serviceType;
    final targetProvider = _providerCode;
    final matchCode = preferredCode ?? _selectedPackage?['code']?.toString();
    final fallback = _applyPricingToList(_fallbackPackages[targetProvider] ?? [], targetService, targetProvider);
    setState(() {
      _isLoadingPackages = true;
      _packages = fallback;
      if (matchCode != null) {
        final matched = fallback.where((p) => p['code']?.toString() == matchCode).firstOrNull;
        final defaultPick = targetService == 'Data'
            ? (HotDealCurator.curate(fallback, serviceHint: 'Data', maxCount: 1).firstOrNull?.raw ??
                (fallback.isNotEmpty ? fallback.first : null))
            : (fallback.isNotEmpty ? fallback.first : null);
        _selectedPackage = matched ?? _selectedPackage ?? defaultPick;
      } else {
        _selectedPackage = targetService == 'Data'
            ? (HotDealCurator.curate(fallback, serviceHint: 'Data', maxCount: 1).firstOrNull?.raw ??
                (fallback.isNotEmpty ? fallback.first : null))
            : (fallback.isNotEmpty ? fallback.first : null);
      }
    });

    try {
      final live = await VtPassService.fetchVariations(targetProvider, targetService);
      if (!mounted || targetProvider != _providerCode || targetService != _serviceType) return;
      if (live != null && live.isNotEmpty) {
        final mapped = live
            .map<Map<String, dynamic>>((v) => {
                  'name': v['name'].toString(),
                  'code': v['variation_code'].toString(),
                  'base_amount': (v['base_amount'] as num?)?.toDouble() ?? (v['variation_amount'] as num).toDouble(),
                  'amount': (v['variation_amount'] as num).toDouble(),
                  'cashback_amount': (v['cashback_amount'] as num?)?.toDouble() ?? 0.0,
                  'data_type': (v['data_type'] ?? '').toString(),
                })
            .toList();
        final currentCode = preferredCode ?? _selectedPackage?['code']?.toString();
        final matchedLive = currentCode != null
            ? mapped.where((p) => p['code']?.toString() == currentCode).firstOrNull
            : null;
        final topHot = targetService == 'Data'
            ? HotDealCurator.curate(mapped, serviceHint: 'Data', maxCount: 1).firstOrNull?.raw
            : null;
        setState(() {
          _packages = mapped;
          _selectedPackage = matchedLive ?? topHot ?? mapped.first;
        });
      }
    } catch (e) {
      debugPrint('BulkSubscriptionScreen fetch variations error: $e');
    } finally {
      if (mounted && targetProvider == _providerCode) {
        setState(() => _isLoadingPackages = false);
      }
    }
  }

  String? _validateReceiver(String raw, String serviceType, String providerCode) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Receiver ID is required.';
    if (serviceType == 'Airtime' || serviceType == 'Data') {
      if (providerCode.trim().toLowerCase() == 'all') {
        final local = NetworkPrefixUtils.toLocalNumber(trimmed);
        if (local.length != 11 || !local.startsWith('0')) {
          return 'Enter a valid 11-digit Nigerian phone number (e.g. 08031234567).';
        }
        if (NetworkPrefixUtils.detectNetworkCode(local) == null) {
          return 'Unrecognized Nigerian mobile prefix (${local.substring(0, 4)}).';
        }
        return null;
      }
      return NetworkPrefixUtils.validatePhoneForProvider(trimmed, providerCode);
    }
    if (serviceType == 'Electricity') {
      return NetworkPrefixUtils.validateMeterNumber(trimmed);
    }
    if (serviceType == 'Cable TV') {
      final digits = trimmed.replaceAll(RegExp(r'\D'), '');
      if (digits.length < 8 || digits.length > 14) {
        return 'Enter a valid Smartcard / IUC number (8 to 14 digits).';
      }
      return null;
    }
    if (serviceType == 'WAEC') {
      final local = NetworkPrefixUtils.toLocalNumber(trimmed);
      if (local.length != 11 || !local.startsWith('0')) {
        return 'Enter a valid 11-digit recipient phone number.';
      }
      return null;
    }
    if (serviceType == 'JAMB') {
      if (trimmed.length < 10) return 'Enter a valid JAMB Profile ID.';
      return null;
    }
    if (trimmed.length < 3) return 'Enter a valid account / customer ID.';
    return null;
  }

  String _normalizeReceiver(String raw, String serviceType) {
    final trimmed = raw.trim();
    if (serviceType == 'Airtime' || serviceType == 'Data' || serviceType == 'WAEC') {
      return NetworkPrefixUtils.toLocalNumber(trimmed);
    }
    if (serviceType == 'Electricity' || serviceType == 'Cable TV') {
      return trimmed.replaceAll(RegExp(r'\D'), '');
    }
    return trimmed;
  }

  Future<void> _createOrRenameListDialog({_BulkReceiverList? existing}) async {
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) {
      _showSnack('Please sign in to manage receiver lists.', isError: true);
      return;
    }

    final nameController = TextEditingController(text: existing?.name ?? '');
    bool allowAllNetworks = _isPhoneSharedMode;
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            existing == null
                ? context.trRead('create_service_list', {'svc': _serviceType})
                : context.trRead('rename_list'),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (existing == null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.primaryForest.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _isPhoneSharedMode && allowAllNetworks
                        ? context.trRead('reusable_all_networks')
                        : context.trRead('matched_to_svc_provider', {
                            'svc': _serviceType,
                            'provider': _currentProviderName,
                          }),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(ctx).brightness == Brightness.dark
                          ? const Color(0xFF4ADE80)
                          : AppColors.primaryForest,
                    ),
                  ),
                ),
                if (_isPhoneSharedMode) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: allowAllNetworks,
                    title: Text(
                      context.trRead('allow_all_networks'),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      context.trRead('allow_all_networks_sub'),
                      style: const TextStyle(fontSize: 11),
                    ),
                    onChanged: (v) => setDlgState(() => allowAllNetworks = v),
                  ),
                ],
                const SizedBox(height: 10),
              ],
              TextField(
                controller: nameController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: context.trRead('list_name_label'),
                  hintText: _isPhoneSharedMode
                      ? context.trRead('list_name_hint_phones')
                      : context.trRead('list_name_hint_other'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.trRead('cancel'))),
            ElevatedButton(
              onPressed: () {
                final text = nameController.text.trim();
                if (text.isNotEmpty) Navigator.pop(ctx, text);
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
              child: Text(existing == null ? context.trRead('create_list_btn') : context.trRead('save')),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();

    if (saved == null || !mounted) return;

    try {
      if (existing == null) {
        final targetProviderCode = (_isPhoneSharedMode && allowAllNetworks) ? 'all' : _providerCode;
        final targetProviderName = (_isPhoneSharedMode && allowAllNetworks) ? 'All Networks' : _currentProviderName;
        final inserted = await SupabaseService.client
            .from('bulk_receiver_lists')
            .insert({
              'profile_id': user.id,
              'name': saved,
              'service_type': _serviceType,
              'provider_code': targetProviderCode,
              'provider_name': targetProviderName,
            })
            .select()
            .single();

        final created = _BulkReceiverList(
          id: inserted['id'].toString(),
          name: inserted['name'].toString(),
          serviceType: inserted['service_type'].toString(),
          providerCode: inserted['provider_code'].toString(),
          providerName: inserted['provider_name'].toString(),
        );
        setState(() {
          _allLists.insert(0, created);
          _selectedListId = created.id;
          _networkFilterConfirmed = false;
        });
        _scheduleDraftSave(immediate: true);
        _showSnack('Created "${created.name}". Add receivers or import CSV below!');
      } else {
        await SupabaseService.client
            .from('bulk_receiver_lists')
            .update({'name': saved, 'updated_at': DateTime.now().toIso8601String()})
            .eq('id', existing.id);

        setState(() {
          final idx = _allLists.indexWhere((l) => l.id == existing.id);
          if (idx != -1) _allLists[idx] = _allLists[idx].copyWith(name: saved);
        });
        _showSnack('List renamed to "$saved".');
      }
    } catch (e) {
      _showSnack('Could not save list: $e', isError: true);
    }
  }

  Future<void> _deleteList(_BulkReceiverList list) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(context.trRead('delete_list_title')),
        content: Text(context.trRead('delete_list_body', {'name': list.name, 'count': '${list.receivers.length}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.trRead('cancel'))),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.errorRed, foregroundColor: Colors.white),
            child: Text(context.trRead('delete')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      await SupabaseService.client.from('bulk_receiver_lists').delete().eq('id', list.id);
      setState(() {
        _allLists.removeWhere((l) => l.id == list.id);
        _scheduledSubs.removeWhere((s) => s.listId == list.id);
        _executionRows = [];
        _ensureSelectedListMatches();
      });
      _showSnack('Deleted "${list.name}".');
    } catch (e) {
      _showSnack('Could not delete list: $e', isError: true);
    }
  }

  Future<void> _addOrEditReceiverSheet(_BulkReceiverList list, {_BulkReceiver? existing}) async {
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return;

    final isElectricity = list.serviceType == 'Electricity';
    final meta = _services.firstWhere((s) => s.name == list.serviceType, orElse: () => _services.first);
    final idController = TextEditingController(text: existing?.identifier ?? '');
    final labelController = TextEditingController(text: existing?.label ?? '');
    String meterType = existing?.meterType ?? _electricityType;
    String? inlineError;

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final insets = MediaQuery.of(ctx).viewInsets;
          return SafeArea(
            top: false,
            child: Container(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + insets.bottom),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E201E) : Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            existing == null
                                ? context.trRead('add_receiver_to', {'name': list.name})
                                : context.trRead('edit_receiver'),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(LucideIcons.x)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      meta.isPhoneCarrierLocked
                          ? (list.providerCode == 'all'
                              ? context.trRead('all_networks_accepted')
                              : context.trRead('network_locked_to', {
                                  'provider': NetworkPrefixUtils.providerDisplayName(list.providerCode),
                                }))
                          : '${context.trRead('provider')}: ${list.providerName}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: idController,
                      keyboardType: list.serviceType == 'Betting' || list.serviceType == 'JAMB'
                          ? TextInputType.text
                          : TextInputType.number,
                      decoration: InputDecoration(
                        labelText: meta.receiverLabel,
                        hintText: meta.receiverHint,
                        prefixIcon: Icon(meta.icon),
                        errorText: inlineError,
                      ),
                      onChanged: (_) {
                        if (inlineError != null) setModalState(() => inlineError = null);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: labelController,
                      decoration: InputDecoration(
                        labelText: context.trRead('receiver_label_opt'),
                        hintText: context.trRead('receiver_label_hint'),
                        prefixIcon: const Icon(LucideIcons.user),
                      ),
                    ),
                    if (isElectricity) ...[
                      const SizedBox(height: 12),
                      Text(context.trRead('meter_type_label'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: ['prepaid', 'postpaid'].map((t) {
                          return ChoiceChip(
                            showCheckmark: false,
                            label: Text(t.toUpperCase()),
                            selected: meterType == t,
                            onSelected: (_) => setModalState(() => meterType = t),
                            selectedColor: AppColors.primaryForest,
                            labelStyle: TextStyle(
                              color: meterType == t ? Colors.white : null,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          final rawId = idController.text.trim();
                          final err = _validateReceiver(rawId, list.serviceType, list.providerCode);
                          if (err != null) {
                            setModalState(() => inlineError = err);
                            return;
                          }
                          final normalizedId = _normalizeReceiver(rawId, list.serviceType);
                          final duplicate = list.receivers.any(
                            (r) => r.identifier == normalizedId && r.id != existing?.id,
                          );
                          if (duplicate) {
                            setModalState(() => inlineError = context.trRead('receiver_already_in_list', {'name': list.name}));
                            return;
                          }
                          Navigator.pop(ctx, {
                            'identifier': normalizedId,
                            'label': labelController.text.trim(),
                            'meter_type': isElectricity ? meterType : null,
                          });
                        },
                        icon: Icon(existing == null ? LucideIcons.plus : LucideIcons.save, size: 16),
                        label: Text(existing == null ? context.trRead('add_receiver_btn') : context.trRead('save_changes_btn')),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    idController.dispose();
    labelController.dispose();

    if (result == null || !mounted) return;

    try {
      if (existing == null) {
        final inserted = await SupabaseService.client
            .from('bulk_receivers')
            .insert({
              'list_id': list.id,
              'profile_id': user.id,
              'identifier': result['identifier'],
              'label': result['label'],
              'meter_type': result['meter_type'],
            })
            .select()
            .single();

        final created = _BulkReceiver.fromJson(inserted);
        setState(() {
          final idx = _allLists.indexWhere((l) => l.id == list.id);
          if (idx != -1) {
            _allLists[idx] = _allLists[idx].copyWith(receivers: [..._allLists[idx].receivers, created]);
          }
        });
        _showSnack('Receiver added to "${list.name}".');
      } else {
        await SupabaseService.client
            .from('bulk_receivers')
            .update({
              'identifier': result['identifier'],
              'label': result['label'],
              'meter_type': result['meter_type'],
            })
            .eq('id', existing.id);

        final updated = _BulkReceiver(
          id: existing.id,
          listId: list.id,
          identifier: result['identifier'].toString(),
          label: result['label'].toString(),
          meterType: result['meter_type']?.toString(),
        );
        setState(() {
          final idx = _allLists.indexWhere((l) => l.id == list.id);
          if (idx != -1) {
            final recs = _allLists[idx].receivers.map((r) => r.id == existing.id ? updated : r).toList();
            _allLists[idx] = _allLists[idx].copyWith(receivers: recs);
          }
        });
        _showSnack('Receiver updated.');
      }
    } catch (e) {
      _showSnack('Could not save receiver: $e', isError: true);
    }
  }

  Future<void> _deleteReceiver(_BulkReceiverList list, _BulkReceiver receiver) async {
    try {
      await SupabaseService.client.from('bulk_receivers').delete().eq('id', receiver.id);
      setState(() {
        final idx = _allLists.indexWhere((l) => l.id == list.id);
        if (idx != -1) {
          _allLists[idx] = _allLists[idx].copyWith(
            receivers: _allLists[idx].receivers.where((r) => r.id != receiver.id).toList(),
          );
        }
      });
      _showSnack('Removed ${receiver.identifier}.');
    } catch (e) {
      _showSnack('Could not remove receiver: $e', isError: true);
    }
  }

  Future<void> _openPackagePicker() async {
    if (_packages.isEmpty) {
      await _fetchPackages();
    }
    if (!mounted || _packages.isEmpty) return;
    final wasTour = CoachmarkModal.activeTipId == 'bulk_sub_tour';
    if (wasTour) CoachmarkModal.dismissActive(markSessionDismissed: false);
    final picked = await PackagePickerSheet.show(
      context,
      title: '$_currentProviderName $_serviceType Packages',
      packages: _packages,
      selectedCode: _selectedPackage?['code']?.toString(),
    );
    if (picked != null && mounted) {
      setState(() => _selectedPackage = picked);
      _scheduleDraftSave(immediate: true);
    }
    if (wasTour && mounted) {
      _resumeBulkTourAt(picked != null ? 3 : 2);
    }
  }

  Future<void> _pickScheduleDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _scheduleDate.isBefore(now) ? now : _scheduleDate,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) {
      setState(() => _scheduleDate = picked);
      _scheduleDraftSave(immediate: true);
    }
  }

  Future<void> _pickScheduleTime() async {
    final picked = await showTimePicker(context: context, initialTime: _scheduleTime);
    if (picked != null && mounted) {
      setState(() => _scheduleTime = picked);
      _scheduleDraftSave(immediate: true);
    }
  }

  Future<void> _openCsvImportSheet({_BulkReceiverList? targetList}) async {
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) {
      _showSnack('Please sign in to import receivers.', isError: true);
      return;
    }

    final outcome = await BulkCsvImportSheet.show(
      context,
      serviceType: _serviceType,
      currentProviderCode: _providerCode,
      currentProviderName: _currentProviderName,
      activeListName: targetList?.name,
      activeListProviderCode: targetList?.providerCode,
      existingIdentifiers: targetList?.receivers.map((r) => r.identifier).toSet() ?? const {},
    );
    if (outcome == null || outcome.receivers.isEmpty || !mounted) return;

    try {
      String listId;
      _BulkReceiverList? workingList = targetList;

      if (outcome.createNewList || targetList == null) {
        final insertedList = await SupabaseService.client
            .from('bulk_receiver_lists')
            .insert({
              'profile_id': user.id,
              'name': (outcome.newListName?.trim().isNotEmpty == true)
                  ? outcome.newListName!.trim()
                  : 'Imported $_serviceType List',
              'service_type': _serviceType,
              'provider_code': outcome.providerCode,
              'provider_name': outcome.providerName,
            })
            .select()
            .single();

        workingList = _BulkReceiverList(
          id: insertedList['id'].toString(),
          name: insertedList['name'].toString(),
          serviceType: insertedList['service_type'].toString(),
          providerCode: insertedList['provider_code'].toString(),
          providerName: insertedList['provider_name'].toString(),
        );
        listId = workingList.id;
      } else {
        listId = targetList.id;
      }

      final payload = outcome.receivers
          .map((r) => {
                'list_id': listId,
                'profile_id': user.id,
                'identifier': r.identifier,
                'label': r.label,
                'meter_type': r.meterType,
              })
          .toList();

      final insertedRows = await SupabaseService.client
          .from('bulk_receivers')
          .insert(payload)
          .select();

      final added = (insertedRows as List)
          .map((j) => _BulkReceiver.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList();

      setState(() {
        if (outcome.createNewList || targetList == null) {
          _allLists.insert(0, workingList!.copyWith(receivers: added));
          _selectedListId = workingList.id;
        } else {
          final idx = _allLists.indexWhere((l) => l.id == listId);
          if (idx != -1) {
            _allLists[idx] = _allLists[idx].copyWith(
              receivers: [..._allLists[idx].receivers, ...added],
            );
          }
        }
        _networkFilterConfirmed = false;
        _showExcludedPreview = false;
        _executionRows = [];
      });
      _scheduleDraftSave(immediate: true);
      _showSnack('Imported ${added.length} receiver${added.length == 1 ? '' : 's'} into "${workingList!.name}".');
    } catch (e) {
      _showSnack('CSV import failed: $e', isError: true);
    }
  }

  Future<void> _scheduleBulkSubscription(WalletProvider wp) async {
    final list = _selectedList;
    final eligible = _eligibleForList(list);
    final excluded = _excludedForList(list);
    if (list == null || eligible.isEmpty) {
      _showSnack(
        list != null && list.receivers.isNotEmpty
            ? 'No receivers in "${list.name}" match $_currentProviderName.'
            : 'Select a list with at least one receiver first.',
        isError: true,
      );
      return;
    }
    if (_isPhoneSharedMode && excluded.isNotEmpty && !_networkFilterConfirmed) {
      _showSnack(context.trRead('confirm_filtered_first', {'provider': _currentProviderName}), isError: true);
      return;
    }
    if (_unitAmount <= 0) {
      _showSnack(context.trRead('select_pkg_or_amt_first'), isError: true);
      return;
    }
    if (_serviceType == 'Electricity' && _unitBaseAmount < 1000) {
      _showSnack(context.trRead('electricity_min_error'), isError: true);
      return;
    }
    final when = _combinedScheduleDateTime;
    if (when.isBefore(DateTime.now())) {
      _showSnack(context.trRead('choose_future_datetime'), isError: true);
      return;
    }

    final totalAmount = _unitAmount * eligible.length;
    if (wp.availableBalance < totalAmount) {
      _showSnack(context.trRead('insufficient_bal_needed', {'amt': CurrencyFormatter.format(totalAmount)}), isError: true);
      return;
    }

    final effectiveProviderCode = (_serviceType == 'Airtime' && _airtimeAllNetworks) ? 'all' : _providerCode;
    final scopeLabel = effectiveProviderCode == 'all' ? 'All Networks' : _currentProviderName;

    final authorized = await TransactionSecurityGate.authorize(
      context,
      reason: 'Lock ${CurrencyFormatter.format(totalAmount)} for scheduled bulk $_serviceType ($scopeLabel • ${eligible.length})',
    );
    if (!authorized || !mounted) return;

    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return;

    final title = _scheduleTitleController.text.trim().isNotEmpty
        ? _scheduleTitleController.text.trim()
        : 'Bulk $_serviceType • ${list.name} ($scopeLabel)';

    setState(() => _isScheduling = true);
    try {
      String? variationCode;
      if (_serviceMeta.hasPackages) {
        variationCode = _selectedPackage?['code']?.toString();
      } else if (_serviceType == 'Electricity') {
        variationCode = _electricityType;
      }

      // IMPORTANT: keep isAutomatic=false on this linked escrow budget so pg_cron
      // executes ONLY scheduled_bulk_subscriptions (never double-firing budgets).
      final budgetOk = await wp.createBudget(
        title: title,
        amount: totalAmount,
        serviceType: _serviceType == 'Airtime' ? 'Data' : (_serviceType == 'Smile' ? 'Data' : _serviceType),
        providerName: effectiveProviderCode,
        target: 'LIST:${list.name} (${eligible.length} • $scopeLabel)',
        variationCode: variationCode,
        isAutomatic: false,
        frequency: _scheduleFrequency,
        subscriptionCost: totalAmount,
        scheduledAt: when,
      );

      if (!budgetOk) throw Exception('Could not lock budget funds for this scheduled run.');

      String? linkedBudgetId;
      for (final b in wp.budgets) {
        if (b.title == title && b.status == 'active') {
          linkedBudgetId = b.id;
          break;
        }
      }

      final inserted = await SupabaseService.client
          .from('scheduled_bulk_subscriptions')
          .insert({
            'profile_id': user.id,
            'list_id': list.id,
            'budget_id': linkedBudgetId,
            'title': title,
            'service_type': _serviceType,
            'provider_code': effectiveProviderCode,
            'package_name': _packageDisplayLabel,
            'variation_code': variationCode,
            'unit_amount': _unitAmount,
            'frequency': _scheduleFrequency,
            'next_run_date': when.toUtc().toIso8601String(),
            'status': 'active',
          })
          .select()
          .single();

      if (mounted) {
        setState(() {
          _scheduledSubs.insert(0, _ScheduledBulkSub.fromJson(inserted));
          _scheduleTitleController.clear();
          _scheduleEnabled = false;
        });
        await _clearDraft();
        _showSnack('Bulk subscription scheduled for ${_formatDateTime(when)} and funds locked!');
      }
    } catch (e) {
      _showSnack('Scheduling failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isScheduling = false);
    }
  }

  Future<void> _cancelScheduledSub(_ScheduledBulkSub sub, WalletProvider wp) async {
    try {
      await SupabaseService.client
          .from('scheduled_bulk_subscriptions')
          .update({'status': 'cancelled'})
          .eq('id', sub.id);
      if (sub.budgetId != null) {
        await wp.cancelBudget(sub.budgetId!);
      }
      if (mounted) {
        setState(() => _scheduledSubs.removeWhere((s) => s.id == sub.id));
        _showSnack('Scheduled run cancelled${sub.budgetId != null ? ' and funds unlocked' : ''}.');
      }
    } catch (e) {
      _showSnack('Could not cancel scheduled run: $e', isError: true);
    }
  }

  Future<void> _executeBulkNow(WalletProvider wp) async {
    final list = _selectedList;
    final eligible = _eligibleForList(list);
    final excluded = _excludedForList(list);
    if (list == null || eligible.isEmpty) {
      _showSnack(
        list != null && list.receivers.isNotEmpty
            ? 'No receivers in "${list.name}" match $_currentProviderName.'
            : 'Select a list with at least one receiver.',
        isError: true,
      );
      return;
    }
    if (_isPhoneSharedMode && excluded.isNotEmpty && !_networkFilterConfirmed) {
      _showSnack(context.trRead('confirm_filtered_first', {'provider': _currentProviderName}), isError: true);
      return;
    }
    final unitCharge = _unitAmount;
    final unitVendorBase = _unitBaseAmount;
    if (unitCharge <= 0) {
      _showSnack(context.trRead('select_pkg_or_amt_first'), isError: true);
      return;
    }
    if (_serviceType == 'Electricity' && unitVendorBase < 1000) {
      _showSnack(context.trRead('electricity_min_error'), isError: true);
      return;
    }
    if (_serviceMeta.hasPackages && _selectedPackage == null) {
      _showSnack(context.trRead('select_pkg_or_amt_first'), isError: true);
      return;
    }

    final totalCost = unitCharge * eligible.length;
    if (wp.availableBalance < totalCost) {
      _showSnack(context.trRead('insufficient_bal_needed', {'amt': CurrencyFormatter.format(totalCost)}), isError: true);
      return;
    }

    final isAutoRouteAirtime = _serviceType == 'Airtime' && _airtimeAllNetworks;
    final scopeSummary = isAutoRouteAirtime ? 'All Networks (Auto-routed)' : _currentProviderName;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(context.trRead('confirm_bulk_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${context.trRead('service_type')}: $_serviceType'),
            Text('${context.trRead('provider')}: $scopeSummary'),
            Text('${context.trRead('package_label')}: $_packageDisplayLabel'),
            Text('${context.trRead('list_name_label')}: ${list.name} (${eligible.length}/${list.receivers.length})'),
            if (excluded.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  context.trRead('other_networks_excluded', {'n': '${excluded.length}'}),
                  style: const TextStyle(fontSize: 12, color: Colors.orange, fontWeight: FontWeight.w600),
                ),
              ),
            if (_unitCashback > 0)
              Text(
                context.trRead('cashback_reward_label', {'amt': CurrencyFormatter.format(_unitCashback * eligible.length)}),
                style: const TextStyle(color: AppColors.successGreen, fontWeight: FontWeight.w600),
              ),
            const Divider(height: 16),
            Text(
              context.trRead('total_charge_label', {'amt': CurrencyFormatter.format(totalCost)}),
              style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryForest),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.trRead('cancel'))),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
            child: Text(context.trRead('execute_now_btn')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final authorized = await TransactionSecurityGate.authorize(
      context,
      reason: 'Authorize bulk $_serviceType of ${CurrencyFormatter.format(totalCost)}',
    );
    if (!authorized || !mounted) return;

    final rows = eligible.map((r) => _ExecutionRow(receiver: r)).toList();
    setState(() {
      _isExecuting = true;
      _executionRows = rows;
    });

    double remainingBudget = wp.availableBalance;
    int successCount = 0;
    int pendingCount = 0;
    int failCount = 0;
    final pkgCode = _serviceMeta.hasPackages
        ? _selectedPackage!['code'].toString()
        : (_serviceType == 'Electricity' ? _electricityType : null);

    for (final row in rows) {
      if (!mounted) break;

      if (remainingBudget < unitCharge) {
        setState(() {
          row.state = _RowExecState.failed;
          row.message = 'Skipped: insufficient remaining wallet balance.';
        });
        failCount++;
        continue;
      }

      final rowProviderCode = isAutoRouteAirtime
          ? (NetworkPrefixUtils.detectNetworkCode(row.receiver.identifier) ?? _providerCode)
          : _providerCode;
      final rowProviderLabel = isAutoRouteAirtime
          ? NetworkPrefixUtils.providerDisplayName(rowProviderCode)
          : _currentProviderName;

      setState(() {
        row.state = _RowExecState.processing;
        row.message = 'Sending $_serviceType ($rowProviderLabel) to ${row.receiver.identifier}...';
      });

      final variationCode = _serviceMeta.hasPackages
          ? _selectedPackage!['code'].toString()
          : (_serviceType == 'Electricity' ? (row.receiver.meterType ?? _electricityType) : null);

      final result = await VtPassService.purchaseProduct(
        serviceType: _serviceType,
        target: row.receiver.identifier,
        amount: unitVendorBase > 0 ? unitVendorBase : unitCharge,
        providerName: rowProviderCode,
        packageName: _serviceMeta.hasPackages ? _selectedPackage!['name'].toString() : null,
        variationCode: variationCode,
        phone: (_serviceType == 'Airtime' || _serviceType == 'Data' || _serviceType == 'WAEC' || _serviceType == 'Smile')
            ? row.receiver.identifier
            : (SupabaseService.client.auth.currentUser?.phone ?? '08000000000'),
      );

      if (!mounted) break;

      if (result.success) {
        final ok = await wp.payBill(
          amount: unitCharge,
          serviceName: 'Bulk $_serviceType • $rowProviderLabel',
          billDetails: '$_packageDisplayLabel → ${row.receiver.identifier}',
          category: TransactionCategory.bills,
          vendorReference: result.transactionId,
          baseAmount: unitVendorBase > 0 ? unitVendorBase : unitCharge,
          serviceType: _serviceType,
          providerName: rowProviderCode,
          packageCode: pkgCode,
        );
        remainingBudget -= unitCharge;
        final tokenNote = (result.token != null && result.token!.isNotEmpty)
            ? ' • Token: ${result.token}'
            : ((result.carddetails != null && result.carddetails!.isNotEmpty) ? ' • PIN: ${result.carddetails}' : '');
        setState(() {
          row.state = ok ? _RowExecState.success : _RowExecState.pending;
          row.message = ok
              ? 'Delivered ($rowProviderLabel). Ref: ${result.transactionId ?? 'N/A'}$tokenNote'
              : 'Vended (Ref: ${result.transactionId ?? 'N/A'}), wallet sync pending verification.';
        });
        if (ok) {
          successCount++;
        } else {
          pendingCount++;
        }
      } else if (result.isPending) {
        await wp.logPendingTransaction(
          amount: unitCharge,
          serviceName: 'Bulk $_serviceType • $rowProviderLabel',
          billDetails: '$_packageDisplayLabel → ${row.receiver.identifier}',
          category: TransactionCategory.bills,
          errorReason: result.error ?? 'Awaiting operator confirmation',
          vendorReference: result.transactionId,
        );
        remainingBudget -= unitCharge;
        setState(() {
          row.state = _RowExecState.pending;
          row.message = '${result.error ?? 'Pending confirmation.'} Ref: ${result.transactionId ?? 'Pending'}';
        });
        pendingCount++;
      } else {
        setState(() {
          row.state = _RowExecState.failed;
          row.message = result.error ?? 'Subscription failed for ${row.receiver.identifier}.';
        });
        failCount++;
      }
    }

    if (mounted) {
      setState(() => _isExecuting = false);
      if (successCount > 0 || pendingCount > 0) {
        await _clearDraft();
      }
      await wp.loadState();
      _showSnack(
        'Bulk run complete: $successCount succeeded, $pendingCount pending, $failCount failed.',
        isError: failCount > 0 && successCount == 0,
      );
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: isError ? AppColors.errorRed : AppColors.primaryForest),
    );
  }

  Color _ddColor(bool isDark) => isDark ? const Color(0xFF1B2420) : Colors.white;
  TextStyle _ddStyle(bool isDark) => TextStyle(
        color: isDark ? const Color(0xFFF0F4F2) : const Color(0xFF1A1A1A),
        fontSize: 14,
        fontWeight: FontWeight.w500,
      );

  String _serviceDisplayName(BuildContext context, String name) {
    switch (name) {
      case 'Airtime':
        return context.tr('svc_airtime');
      case 'Data':
        return context.tr('svc_data');
      case 'Electricity':
        return context.tr('svc_electricity');
      case 'Cable TV':
        return context.tr('svc_cable');
      case 'Betting':
        return context.tr('svc_betting');
      default:
        return name;
    }
  }

  String _freqLabel(BuildContext context, String freq) {
    switch (freq) {
      case 'daily':
        return context.tr('daily');
      case 'weekly':
        return context.tr('weekly');
      case 'monthly':
        return context.tr('monthly');
      default:
        return context.tr('one_time');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final wp = Provider.of<WalletProvider>(context);
    final matches = _matchingLists;
    final activeList = _selectedList;
    final eligibleReceivers = _eligibleForList(activeList);
    final excludedReceivers = _excludedForList(activeList);
    final netCounts = _networkCountsForList(activeList);
    final receiverCount = eligibleReceivers.length;
    final totalCost = _unitAmount * receiverCount;
    final hasEnoughBalance = wp.availableBalance >= totalCost;
    final needsFilterConfirmation =
        _isPhoneSharedMode && excludedReceivers.isNotEmpty && !_networkFilterConfirmed;

    // High-contrast, neutral dark & crisp light design tokens
    final pageBg = isDark ? const Color(0xFF0C1114) : const Color(0xFFF3F6F8);
    final cardColor = isDark ? const Color(0xFF141B1F) : Colors.white;
    final surfaceAlt = isDark ? const Color(0xFF1C262B) : const Color(0xFFF4F7F6);
    final borderCol = isDark ? const Color(0xFF2D3A41) : const Color(0xFFD9E1E5);
    final primaryText = isDark ? const Color(0xFFF3F6F8) : const Color(0xFF0F172A);
    final secondaryText = isDark ? const Color(0xFFA8B6C0) : const Color(0xFF475569);
    final accentFg = isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest;
    final accentTint = isDark ? const Color(0xFF1A3A2B) : const Color(0xFFE6F4ED);
    final successFg = isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final dangerFg = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    final warnFg = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    Color vividIconColor(Color base) =>
        isDark ? (Color.lerp(base, Colors.white, 0.30) ?? base) : base;

    Widget buildBalanceHero({bool isWide = false}) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 18, vertical: isWide ? 18 : 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF005A3A), Color(0xFF082E21)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: AppColors.primaryForest.withValues(alpha: 0.22),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 12,
          spacing: 16,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(LucideIcons.wallet, color: AppColors.accentLime, size: 22),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('available_balance'),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      CurrencyFormatter.format(wp.availableBalance),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isWide ? 25 : 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isWide) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_serviceMeta.icon, color: Colors.white, size: 16),
                        const SizedBox(width: 6),
                        Text(
                          '$_serviceType • $_currentProviderName',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const FundWalletScreen()),
                  ),
                  icon: const Icon(LucideIcons.plusCircle, size: 17),
                  label: Text(context.tr('fund_wallet'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accentLime,
                    foregroundColor: const Color(0xFF0A241A),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    elevation: 0,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    Widget buildDraftBanner() {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: accentTint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accentFg.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(LucideIcons.fileClock, size: 18, color: accentFg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _draftUpdatedAt != null
                    ? 'Draft restored • ${_formatDateTime(_draftUpdatedAt!)}'
                    : 'Draft restored — continue where you left off.',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: primaryText,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton.icon(
              onPressed: () => _clearDraft(resetForm: true),
              icon: const Icon(LucideIcons.x, size: 14),
              label: const Text('Clear', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 30),
                foregroundColor: accentFg,
              ),
            ),
          ],
        ),
      );
    }

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: borderCol, width: 1.2),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: accentFg, width: 1.8),
    );

    InputDecoration fieldDecoration({
      String? labelText,
      String? hintText,
      String? helperText,
      required IconData prefixIcon,
    }) {
      return InputDecoration(
        labelText: labelText,
        hintText: hintText,
        helperText: helperText,
        labelStyle: TextStyle(color: secondaryText, fontWeight: FontWeight.w600),
        hintStyle: TextStyle(color: secondaryText.withValues(alpha: 0.8)),
        helperStyle: TextStyle(color: successFg, fontWeight: FontWeight.w700, fontSize: 11.5),
        filled: true,
        fillColor: surfaceAlt,
        prefixIcon: Icon(prefixIcon, size: 20, color: accentFg),
        enabledBorder: inputBorder,
        focusedBorder: focusedBorder,
        border: inputBorder,
      );
    }

    Widget buildServiceSetupCard(bool isWide) {
      return _buildCard(
        cardColor: cardColor,
        borderColor: borderCol,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KeyedSubtree(
              key: _serviceKey,
              child: _stepHeader('1', context.tr('step_1_service').replaceFirst(RegExp(r'^1\.\s*'), ''), accentTint, accentFg, primaryText),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _services.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: isWide ? 4 : 4,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: isWide ? 1.22 : 0.88,
              ),
              itemBuilder: (_, i) {
                final meta = _services[i];
                final selected = _serviceType == meta.name;
                final iconCol = vividIconColor(meta.color);
                final tileTint = meta.color.withValues(
                  alpha: selected ? (isDark ? 0.26 : 0.16) : (isDark ? 0.14 : 0.08),
                );
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _onServiceChanged(meta.name),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? tileTint : surfaceAlt,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? iconCol : borderCol,
                          width: selected ? 2.0 : 1.1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: isWide ? 40 : 36,
                            height: isWide ? 40 : 36,
                            decoration: BoxDecoration(
                              color: selected
                                  ? meta.color.withValues(alpha: isDark ? 0.34 : 0.20)
                                  : (isDark
                                      ? meta.color.withValues(alpha: 0.18)
                                      : meta.color.withValues(alpha: 0.12)),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: iconCol.withValues(alpha: selected ? 0.7 : 0.35),
                                width: 1.1,
                              ),
                            ),
                            child: Icon(meta.icon, size: isWide ? 21 : 19, color: iconCol),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _serviceDisplayName(context, meta.name),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isWide ? 12.2 : 11.2,
                              fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                              color: selected ? (isDark ? Colors.white : iconCol) : primaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),

            KeyedSubtree(
              key: _providerKey,
              child: _stepHeader('2', context.tr('step_2_provider').replaceFirst(RegExp(r'^2\.\s*'), ''), accentTint, accentFg, primaryText),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              isExpanded: true,
              value: _providerCode,
              dropdownColor: _ddColor(isDark),
              iconEnabledColor: primaryText,
              style: _ddStyle(isDark),
              decoration: fieldDecoration(prefixIcon: _serviceMeta.icon),
              items: _currentProviders
                  .map((p) => DropdownMenuItem(
                        value: p.code,
                        child: Text(p.label, overflow: TextOverflow.ellipsis, maxLines: 1),
                      ))
                  .toList(),
              onChanged: (val) {
                if (val != null) _onProviderChanged(val);
              },
            ),
            const SizedBox(height: 20),

            Row(
              key: _packageKey,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: _stepHeader('3', context.tr('step_3_package').replaceFirst(RegExp(r'^3\.\s*'), ''), accentTint, accentFg, primaryText),
                ),
                if (_isLoadingPackages)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: accentFg),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (_serviceMeta.hasPackages && _serviceType == 'Data') ...[
              HotDealsInlineSection(
                packages: _packages,
                selectedPackage: _selectedPackage,
                isLoading: _isLoadingPackages,
                isLiveCatalog: _packages.length > 6,
                serviceHint: 'Data',
                onSelectPackage: (pkg) {
                  setState(() => _selectedPackage = pkg);
                  _scheduleDraftSave(immediate: true);
                  CoachmarkModal.advanceActive(onlyIfTipId: 'bulk_sub_tour');
                },
                onBrowseAll: _openPackagePicker,
              ),
            ] else if (_serviceMeta.hasPackages) ...[
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _openPackagePicker,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: surfaceAlt,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _selectedPackage != null ? accentFg.withValues(alpha: 0.65) : borderCol,
                      width: _selectedPackage != null ? 1.5 : 1.2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: accentTint,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(LucideIcons.package, size: 20, color: accentFg),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedPackage?['name']?.toString() ?? context.tr('tap_search_plan'),
                              style: TextStyle(
                                fontSize: 13.8,
                                fontWeight: _selectedPackage != null ? FontWeight.w800 : FontWeight.w600,
                                color: _selectedPackage != null ? primaryText : secondaryText,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                            ),
                            if (_selectedPackage != null) ...[
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    CurrencyFormatter.format(_unitAmount),
                                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: accentFg),
                                  ),
                                  if (_unitCashback > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: successFg.withValues(alpha: isDark ? 0.2 : 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        context.tr('cashback_plus', {
                                          'amt': _unitCashback.toStringAsFixed(
                                            _unitCashback == _unitCashback.roundToDouble() ? 0 : 2,
                                          ),
                                        }),
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: successFg),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(LucideIcons.search, size: 20, color: primaryText),
                    ],
                  ),
                ),
              ),
            ] else if (_serviceType == 'Airtime' || _serviceType == 'Betting') ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [100, 200, 500, 1000, 2000].map((amt) {
                  final active = _amountController.text.trim() == '$amt';
                  return ChoiceChip(
                    showCheckmark: false,
                    label: Text('₦$amt'),
                    selected: active,
                    onSelected: (_) {
                      setState(() => _amountController.text = '$amt');
                      _scheduleDraftSave(immediate: true);
                    },
                    backgroundColor: surfaceAlt,
                    selectedColor: AppColors.primaryForest,
                    side: BorderSide(color: active ? accentFg : borderCol, width: active ? 1.4 : 1.1),
                    labelStyle: TextStyle(
                      color: active ? Colors.white : primaryText,
                      fontWeight: FontWeight.w800,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                style: TextStyle(color: primaryText, fontWeight: FontWeight.w700, fontSize: 14.5),
                onChanged: (_) {
                  setState(() {});
                  _scheduleDraftSave();
                },
                decoration: fieldDecoration(
                  labelText: context.tr('bulk_amt_per_receiver'),
                  prefixIcon: LucideIcons.banknote,
                  helperText: _unitAmount > _unitBaseAmount || _unitCashback > 0
                      ? '${context.tr('bulk_total_per_unit', {'amt': CurrencyFormatter.format(_unitAmount)})}${_unitCashback > 0 ? ' • ${context.tr('cashback_plus', {'amt': _unitCashback.toStringAsFixed(_unitCashback == _unitCashback.roundToDouble() ? 0 : 2)})}' : ''}'
                      : null,
                ),
              ),
            ] else ...[
              Wrap(
                spacing: 8,
                children: ['prepaid', 'postpaid'].map((t) {
                  final active = _electricityType == t;
                  return ChoiceChip(
                    showCheckmark: false,
                    label: Text(t.toUpperCase()),
                    selected: active,
                    onSelected: (_) {
                      setState(() => _electricityType = t);
                      _scheduleDraftSave(immediate: true);
                    },
                    backgroundColor: surfaceAlt,
                    selectedColor: AppColors.primaryForest,
                    side: BorderSide(color: active ? accentFg : borderCol, width: active ? 1.4 : 1.1),
                    labelStyle: TextStyle(
                      color: active ? Colors.white : primaryText,
                      fontWeight: FontWeight.w800,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [1000, 2000, 5000, 10000, 20000].map((amt) {
                  final active = _amountController.text.trim() == '$amt';
                  return ChoiceChip(
                    showCheckmark: false,
                    label: Text('₦$amt'),
                    selected: active,
                    onSelected: (_) {
                      setState(() => _amountController.text = '$amt');
                      _scheduleDraftSave(immediate: true);
                    },
                    backgroundColor: surfaceAlt,
                    selectedColor: AppColors.primaryForest,
                    side: BorderSide(color: active ? accentFg : borderCol, width: active ? 1.4 : 1.1),
                    labelStyle: TextStyle(
                      color: active ? Colors.white : primaryText,
                      fontWeight: FontWeight.w800,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                style: TextStyle(color: primaryText, fontWeight: FontWeight.w700, fontSize: 14.5),
                onChanged: (_) {
                  setState(() {});
                  _scheduleDraftSave();
                },
                decoration: fieldDecoration(
                  labelText: context.tr('bulk_amt_per_meter'),
                  prefixIcon: LucideIcons.banknote,
                  helperText: _unitAmount > _unitBaseAmount || _unitCashback > 0
                      ? '${context.tr('bulk_total_per_unit', {'amt': CurrencyFormatter.format(_unitAmount)})}${_unitCashback > 0 ? ' • ${context.tr('cashback_plus', {'amt': _unitCashback.toStringAsFixed(_unitCashback == _unitCashback.roundToDouble() ? 0 : 2)})}' : ''}'
                      : null,
                ).copyWith(
                  errorText: (_amountController.text.trim().isNotEmpty &&
                          (double.tryParse(_amountController.text.trim()) ?? 0) < 1000)
                      ? context.tr('electricity_min_error')
                      : null,
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget buildReceiverListCard() {
      Color carrierColor(String code) {
        switch (code) {
          case 'mtn':
            return isDark ? const Color(0xFFFACC15) : const Color(0xFFB45309);
          case 'airtel':
            return isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
          case 'glo':
            return isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
          case '9mobile':
            return isDark ? const Color(0xFF34D399) : const Color(0xFF0F766E);
          default:
            return secondaryText;
        }
      }

      return _buildCard(
        cardColor: cardColor,
        borderColor: borderCol,
        child: Column(
          key: _listKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                _stepHeader('4', context.tr('step_4_list').replaceFirst(RegExp(r'^4\.\s*'), ''), accentTint, accentFg, primaryText),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      onPressed: () => _openCsvImportSheet(targetList: activeList),
                      style: TextButton.styleFrom(
                        foregroundColor: primaryText,
                        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                      icon: Icon(LucideIcons.fileSpreadsheet, size: 16, color: accentFg),
                      label: Text(context.tr('import_csv')),
                    ),
                    TextButton.icon(
                      onPressed: () => _createOrRenameListDialog(),
                      style: TextButton.styleFrom(
                        foregroundColor: accentFg,
                        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                      icon: const Icon(LucideIcons.plusCircle, size: 16),
                      label: Text(context.tr('bulk_new_list')),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _isPhoneSharedMode
                  ? context.tr('bulk_shared_hint', {'provider': _currentProviderName})
                  : context.tr('bulk_locked_hint', {'service': _serviceDisplayName(context, _serviceType), 'provider': _currentProviderName}),
              style: TextStyle(fontSize: 12, color: secondaryText, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 12),

            if (_isLoadingLists)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: CircularProgressIndicator(color: accentFg),
                ),
              )
            else if (matches.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: surfaceAlt,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderCol, width: 1.2),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: accentTint,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(LucideIcons.users, size: 26, color: accentFg),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _isPhoneSharedMode
                          ? context.tr('bulk_no_phone_lists')
                          : context.tr('bulk_no_provider_list', {'service': _serviceDisplayName(context, _serviceType), 'provider': _currentProviderName}),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: primaryText),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _isPhoneSharedMode
                          ? context.tr('bulk_no_phone_sub')
                          : context.tr('bulk_no_provider_sub'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: secondaryText),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _createOrRenameListDialog(),
                          icon: const Icon(LucideIcons.plus, size: 17),
                          label: Text(context.tr('bulk_create_list'), style: const TextStyle(fontWeight: FontWeight.w800)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryForest,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _openCsvImportSheet(),
                          icon: Icon(LucideIcons.upload, size: 16, color: accentFg),
                          label: Text(context.tr('import_csv'), style: TextStyle(fontWeight: FontWeight.w800, color: primaryText)),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: accentFg.withValues(alpha: 0.6), width: 1.3),
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: activeList?.id,
                dropdownColor: _ddColor(isDark),
                iconEnabledColor: primaryText,
                style: _ddStyle(isDark),
                decoration: fieldDecoration(prefixIcon: LucideIcons.listChecks),
                items: matches
                    .map((l) => DropdownMenuItem(
                          value: l.id,
                          child: Text(
                            _isPhoneSharedMode
                                ? '${l.name} (${l.receivers.length} • ${l.providerCode == 'all' ? 'All Networks' : NetworkPrefixUtils.providerDisplayName(l.providerCode)})'
                                : '${l.name} (${l.receivers.length})',
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ))
                    .toList(),
                onChanged: (val) {
                  setState(() {
                    _selectedListId = val;
                    _executionRows = [];
                    _networkFilterConfirmed = false;
                    _showExcludedPreview = false;
                  });
                  _scheduleDraftSave(immediate: true);
                },
              ),
              if (activeList != null) ...[
                if (_isPhoneSharedMode && activeList.receivers.isNotEmpty) ...[
                  if (_serviceType == 'Airtime') ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          showCheckmark: false,
                          selected: _airtimeAllNetworks,
                          label: Text(context.tr('bulk_all_nets_only', {'count': '${activeList.receivers.length}'})),
                          selectedColor: AppColors.primaryForest,
                          backgroundColor: surfaceAlt,
                          side: BorderSide(color: _airtimeAllNetworks ? accentFg : borderCol),
                          labelStyle: TextStyle(
                            color: _airtimeAllNetworks ? Colors.white : primaryText,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                          onSelected: (_) => setState(() {
                            _airtimeAllNetworks = true;
                            _networkFilterConfirmed = false;
                          }),
                        ),
                        ChoiceChip(
                          showCheckmark: false,
                          selected: !_airtimeAllNetworks,
                          label: Text(context.tr('bulk_provider_only', {'provider': _currentProviderName, 'count': '${netCounts[_providerCode] ?? 0}'})),
                          selectedColor: AppColors.primaryForest,
                          backgroundColor: surfaceAlt,
                          side: BorderSide(color: !_airtimeAllNetworks ? accentFg : borderCol),
                          labelStyle: TextStyle(
                            color: !_airtimeAllNetworks ? Colors.white : primaryText,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                          onSelected: (_) => setState(() {
                            _airtimeAllNetworks = false;
                            _networkFilterConfirmed = false;
                          }),
                        ),
                      ],
                    ),
                  ],
                  if (netCounts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: netCounts.entries.map((e) {
                        final col = carrierColor(e.key);
                        final isTarget = _effectiveFilterCarrier == e.key;
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: col.withValues(alpha: isTarget ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: col.withValues(alpha: isTarget ? 0.8 : 0.35),
                              width: isTarget ? 1.3 : 1,
                            ),
                          ),
                          child: Text(
                            '${e.key == 'unknown' ? 'Unknown' : NetworkPrefixUtils.providerDisplayName(e.key)}: ${e.value}',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: col),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  if (excludedReceivers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (_networkFilterConfirmed ? successFg : warnFg).withValues(alpha: isDark ? 0.14 : 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (_networkFilterConfirmed ? successFg : warnFg).withValues(alpha: 0.45),
                          width: 1.2,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _networkFilterConfirmed ? LucideIcons.checkCircle2 : LucideIcons.filter,
                                size: 17,
                                color: _networkFilterConfirmed ? successFg : warnFg,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  eligibleReceivers.isEmpty
                                      ? 'None of the ${activeList.receivers.length} numbers match $_currentProviderName. Switch network or import $_currentProviderName numbers.'
                                      : 'Filtered ${eligibleReceivers.length} of ${activeList.receivers.length} numbers matching $_currentProviderName (${excludedReceivers.length} on other networks excluded).',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primaryText),
                                ),
                              ),
                            ],
                          ),
                          if (eligibleReceivers.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => setState(() => _networkFilterConfirmed = !_networkFilterConfirmed),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: Checkbox(
                                              value: _networkFilterConfirmed,
                                              activeColor: const Color(0xFF16A34A),
                                              onChanged: (v) => setState(() => _networkFilterConfirmed = v == true),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Confirm ${eligibleReceivers.length} $_currentProviderName recipient${eligibleReceivers.length == 1 ? '' : 's'}',
                                              style: TextStyle(
                                                fontSize: 12.2,
                                                fontWeight: FontWeight.w800,
                                                color: _networkFilterConfirmed ? successFg : primaryText,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => setState(() => _showExcludedPreview = !_showExcludedPreview),
                                  style: TextButton.styleFrom(
                                    foregroundColor: accentFg,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  child: Text(
                                    _showExcludedPreview ? 'Hide Excluded' : 'Show Excluded (${excludedReceivers.length})',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                            if (_showExcludedPreview) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: excludedReceivers.take(12).map((ex) {
                                  final det = NetworkPrefixUtils.detectNetworkCode(ex.identifier);
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: surfaceAlt,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: borderCol),
                                    ),
                                    child: Text(
                                      '${ex.identifier} (${det != null ? NetworkPrefixUtils.providerDisplayName(det) : '?'})',
                                      style: TextStyle(fontSize: 10.5, color: secondaryText, fontWeight: FontWeight.w600),
                                    ),
                                  );
                                }).toList(),
                              ),
                              if (excludedReceivers.length > 12)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '+${excludedReceivers.length - 12} more excluded',
                                    style: TextStyle(fontSize: 10.5, color: secondaryText),
                                  ),
                                ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _addOrEditReceiverSheet(activeList),
                      icon: const Icon(LucideIcons.userPlus, size: 16),
                      label: const Text('Add Receiver', style: TextStyle(fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: accentFg,
                        side: BorderSide(color: accentFg.withValues(alpha: 0.5), width: 1.2),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openCsvImportSheet(targetList: activeList),
                      icon: const Icon(LucideIcons.upload, size: 15),
                      label: const Text('Import CSV', style: TextStyle(fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: primaryText,
                        side: BorderSide(color: borderCol, width: 1.2),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _createOrRenameListDialog(existing: activeList),
                      icon: const Icon(LucideIcons.pencil, size: 15),
                      label: const Text('Rename', style: TextStyle(fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: primaryText,
                        side: BorderSide(color: borderCol, width: 1.2),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _deleteList(activeList),
                      icon: const Icon(LucideIcons.trash2, size: 15),
                      label: const Text('Delete', style: TextStyle(fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: dangerFg,
                        side: BorderSide(color: dangerFg.withValues(alpha: 0.45), width: 1.2),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (activeList.receivers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      context.tr('bulk_list_empty'),
                      style: TextStyle(fontSize: 12.5, color: secondaryText, fontWeight: FontWeight.w500),
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderCol, width: 1.2),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: surfaceAlt,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${_serviceMeta.receiverLabel.toUpperCase()} / LABEL',
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: secondaryText, letterSpacing: 0.5),
                                ),
                              ),
                                Text(
                                  context.tr('bulk_actions_col'),
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: secondaryText, letterSpacing: 0.5),
                                ),
                            ],
                          ),
                        ),
                        for (int i = 0; i < activeList.receivers.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: borderCol.withValues(alpha: 0.7)),
                          _buildReceiverTableRow(
                            activeList,
                            activeList.receivers[i],
                            primaryText: primaryText,
                            secondaryText: secondaryText,
                            accentFg: accentFg,
                            accentTint: accentTint,
                            dangerFg: dangerFg,
                            carrierLabel: _isPhoneSharedMode
                                ? NetworkPrefixUtils.detectNetworkCode(activeList.receivers[i].identifier)
                                : null,
                            carrierColor: _isPhoneSharedMode
                                ? carrierColor(NetworkPrefixUtils.detectNetworkCode(activeList.receivers[i].identifier) ?? '')
                                : null,
                            isExcluded: _isPhoneSharedMode && !_receiverMatchesFilter(activeList.receivers[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ],
          ],
        ),
      );
    }

    Widget buildScheduleCard() {
      return _buildCard(
        cardColor: cardColor,
        borderColor: borderCol,
        child: Column(
          key: _actionsKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: accentTint, borderRadius: BorderRadius.circular(10)),
                  child: Icon(LucideIcons.calendarClock, size: 18, color: accentFg),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('bulk_schedule_title'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: primaryText)),
                      Text(context.tr('bulk_schedule_sub'), style: TextStyle(fontSize: 11.5, color: secondaryText)),
                    ],
                  ),
                ),
                Switch(
                  value: _scheduleEnabled,
                  activeThumbColor: Colors.white,
                  activeTrackColor: const Color(0xFF16A34A),
                  onChanged: (v) {
                    setState(() => _scheduleEnabled = v);
                    _scheduleDraftSave(immediate: true);
                    if (v) CoachmarkModal.advanceActive(onlyIfTipId: 'bulk_sub_tour');
                  },
                ),
              ],
            ),
            if (_scheduleEnabled) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _scheduleTitleController,
                style: TextStyle(color: primaryText, fontWeight: FontWeight.w600),
                onChanged: (_) => _scheduleDraftSave(),
                decoration: fieldDecoration(
                  labelText: context.tr('bulk_sched_name_hint'),
                  hintText: 'e.g. Monthly Team Data',
                  prefixIcon: LucideIcons.tag,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: _scheduleFrequency,
                dropdownColor: _ddColor(isDark),
                iconEnabledColor: primaryText,
                style: _ddStyle(isDark),
                decoration: fieldDecoration(prefixIcon: LucideIcons.repeat),
                items: [
                  DropdownMenuItem(value: 'one_time', child: Text(context.tr('bulk_freq_once'), overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'daily', child: Text(context.tr('daily').toUpperCase(), overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'weekly', child: Text(context.tr('weekly').toUpperCase(), overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'monthly', child: Text(context.tr('monthly').toUpperCase(), overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _scheduleFrequency = v);
                    _scheduleDraftSave(immediate: true);
                  }
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickScheduleDate,
                      icon: Icon(LucideIcons.calendar, size: 16, color: accentFg),
                      label: Text(
                        '${_scheduleDate.day.toString().padLeft(2, '0')}/${_scheduleDate.month.toString().padLeft(2, '0')}/${_scheduleDate.year}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: primaryText, fontWeight: FontWeight.w700),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: surfaceAlt,
                        side: BorderSide(color: borderCol, width: 1.2),
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickScheduleTime,
                      icon: Icon(LucideIcons.clock, size: 16, color: accentFg),
                      label: Text(
                        _scheduleTime.format(context),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: primaryText, fontWeight: FontWeight.w700),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: surfaceAlt,
                        side: BorderSide(color: borderCol, width: 1.2),
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: (_isScheduling || receiverCount == 0 || needsFilterConfirmation)
                      ? null
                      : () => _scheduleBulkSubscription(wp),
                  icon: _isScheduling
                      ? SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: accentFg))
                      : Icon(LucideIcons.lock, size: 16, color: accentFg),
                  label: Text(
                    context.tr('bulk_sched_lock_btn', {'amt': CurrencyFormatter.format(totalCost)}),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accentFg,
                    backgroundColor: accentTint.withValues(alpha: 0.45),
                    side: BorderSide(color: accentFg, width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget buildExecuteSummaryCard() {
      return _buildCard(
        cardColor: cardColor,
        borderColor: borderCol,
        child: Column(
          key: _execKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeader('5', context.tr('bulk_review_exec'), accentTint, accentFg, primaryText),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: surfaceAlt,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderCol),
              ),
              child: Column(
                children: [
                  _summaryRow(context.tr('bulk_row_service'), '${_serviceDisplayName(context, _serviceType)} • $_currentProviderName', secondaryText, primaryText),
                  const SizedBox(height: 6),
                  _summaryRow(context.tr('bulk_row_package'), _packageDisplayLabel, secondaryText, primaryText),
                  const SizedBox(height: 6),
                  _summaryRow(context.tr('bulk_row_receivers'), context.tr('receivers_count', {'count': '$receiverCount'}), secondaryText, primaryText),
                  if (_unitCashback > 0 && receiverCount > 0) ...[
                    const SizedBox(height: 6),
                    _summaryRow(context.tr('bulk_row_cashback'), '+${CurrencyFormatter.format(_unitCashback * receiverCount)}', secondaryText, successFg),
                  ],
                  Divider(height: 18, color: borderCol),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(context.tr('bulk_total_charge'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: primaryText)),
                      Text(
                        CurrencyFormatter.format(totalCost),
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: accentFg),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  receiverCount == 0
                      ? LucideIcons.info
                      : (needsFilterConfirmation
                          ? LucideIcons.filter
                          : (hasEnoughBalance ? LucideIcons.checkCircle2 : LucideIcons.alertCircle)),
                  size: 16,
                  color: receiverCount == 0
                      ? secondaryText
                      : (needsFilterConfirmation ? warnFg : (hasEnoughBalance ? successFg : dangerFg)),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    receiverCount == 0
                        ? (activeList != null && activeList.receivers.isNotEmpty
                            ? context.tr('bulk_no_match_hint', {'provider': _currentProviderName, 'list': activeList.name})
                            : context.tr('bulk_select_list_hint'))
                        : (needsFilterConfirmation
                            ? context.tr('bulk_confirm_filter_hint', {'provider': _currentProviderName})
                            : (hasEnoughBalance
                                ? context.tr('bulk_ready_exec')
                                : context.tr('bulk_deficit_msg', {'amt': CurrencyFormatter.format(totalCost - wp.availableBalance)}))),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: receiverCount == 0
                          ? secondaryText
                          : (needsFilterConfirmation ? warnFg : (hasEnoughBalance ? successFg : dangerFg)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                onPressed: (_isExecuting || receiverCount == 0 || needsFilterConfirmation) ? null : () => _executeBulkNow(wp),
                icon: _isExecuting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                    : const Icon(LucideIcons.send, size: 18),
                label: Text(
                  _isExecuting
                      ? context.tr('bulk_executing')
                      : context.tr('bulk_exec_btn', {'count': '$receiverCount', 'amt': CurrencyFormatter.format(totalCost)}),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryForest,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: isDark ? const Color(0xFF223036) : Colors.grey.shade300,
                  disabledForegroundColor: secondaryText,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget buildExecutionResultsCard() {
      return _buildCard(
        cardColor: cardColor,
        borderColor: borderCol,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.activity, size: 18, color: accentFg),
                const SizedBox(width: 8),
                Text(context.tr('bulk_exec_results'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: primaryText)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              context.tr('bulk_exec_results_sub'),
              style: TextStyle(fontSize: 11.5, color: secondaryText),
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < _executionRows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: borderCol.withValues(alpha: 0.7)),
              _buildExecutionResultRow(
                _executionRows[i],
                primaryText: primaryText,
                secondaryText: secondaryText,
                accentFg: accentFg,
                accentTint: accentTint,
                successFg: successFg,
                dangerFg: dangerFg,
                warnFg: warnFg,
              ),
            ],
          ],
        ),
      );
    }

    Widget buildScheduledRunsCard() {
      return _buildCard(
        cardColor: cardColor,
        borderColor: borderCol,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.history, size: 18, color: accentFg),
                const SizedBox(width: 8),
                Text(context.tr('bulk_scheduled_runs', {'count': '${_scheduledSubs.length}'}), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: primaryText)),
              ],
            ),
            const SizedBox(height: 10),
            for (int i = 0; i < _scheduledSubs.length; i++) ...[
              if (i > 0) Divider(height: 14, color: borderCol.withValues(alpha: 0.7)),
              Builder(builder: (_) {
                final sub = _scheduledSubs[i];
                final st = sub.status.toLowerCase();
                final stColor = st == 'active'
                    ? accentFg
                    : (st == 'paused' ? warnFg : secondaryText);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(color: accentTint, borderRadius: BorderRadius.circular(11)),
                      child: Icon(LucideIcons.calendarClock, color: accentFg, size: 19),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sub.title,
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: primaryText),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: stColor.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  sub.status.toUpperCase(),
                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: stColor),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${_serviceDisplayName(context, sub.serviceType)} • ${_freqLabel(context, sub.frequency)} • ${_formatDateTime(sub.nextRunDate)}',
                            style: TextStyle(fontSize: 12, color: secondaryText, fontWeight: FontWeight.w500),
                          ),
                          if (sub.lastError != null && sub.lastError!.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              sub.lastError!,
                              style: TextStyle(fontSize: 11.5, color: dangerFg, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('bulk_cancel_sched'),
                      icon: Icon(LucideIcons.trash2, size: 18, color: dangerFg),
                      onPressed: () => _cancelScheduledSub(sub, wp),
                    ),
                  ],
                );
              }),
            ],
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: pageBg,
      appBar: AppBar(
        title: Text(context.tr('bulk_subscriptions'), style: const TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: isDark ? const Color(0xFF141B1F) : AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: context.tr('help_tour'),
            onPressed: () => _showBulkTour(forceShow: true),
            icon: const Icon(LucideIcons.helpCircle, size: 20),
          ),
          IconButton(
            tooltip: context.tr('refresh'),
            onPressed: _loadData,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        color: accentFg,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 940;
            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16, vertical: isWide ? 20 : 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1220),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      buildBalanceHero(isWide: isWide),
                      if (_hasRestoredDraft) ...[
                        const SizedBox(height: 12),
                        buildDraftBanner(),
                      ],
                      const SizedBox(height: 18),

                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 7,
                              child: Column(
                                children: [
                                  buildServiceSetupCard(true),
                                  const SizedBox(height: 18),
                                  buildReceiverListCard(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              flex: 5,
                              child: Column(
                                children: [
                                  buildExecuteSummaryCard(),
                                  const SizedBox(height: 18),
                                  buildScheduleCard(),
                                  if (_executionRows.isNotEmpty) ...[
                                    const SizedBox(height: 18),
                                    buildExecutionResultsCard(),
                                  ],
                                  if (_scheduledSubs.isNotEmpty) ...[
                                    const SizedBox(height: 18),
                                    buildScheduledRunsCard(),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        )
                      else ...[
                        buildServiceSetupCard(false),
                        const SizedBox(height: 16),
                        buildReceiverListCard(),
                        const SizedBox(height: 16),
                        buildScheduleCard(),
                        if (receiverCount > 0) ...[
                          const SizedBox(height: 16),
                          buildExecuteSummaryCard(),
                        ],
                        if (_executionRows.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          buildExecutionResultsCard(),
                        ],
                        if (_scheduledSubs.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          buildScheduledRunsCard(),
                        ],
                      ],
                      const SizedBox(height: 28),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _stepHeader(String num, String title, Color badgeBg, Color badgeFg, Color titleColor) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: badgeFg.withValues(alpha: 0.4)),
          ),
          child: Text(
            num,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: badgeFg),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: titleColor),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value, Color labelColor, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 12.5, color: labelColor, fontWeight: FontWeight.w600)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: valueColor, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildCard({required Color cardColor, required Color borderColor, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
      ),
      child: child,
    );
  }

  Widget _buildReceiverTableRow(
    _BulkReceiverList list,
    _BulkReceiver r, {
    required Color primaryText,
    required Color secondaryText,
    required Color accentFg,
    required Color accentTint,
    required Color dangerFg,
    String? carrierLabel,
    Color? carrierColor,
    bool isExcluded = false,
  }) {
    return Opacity(
      opacity: isExcluded ? 0.52 : 1.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accentTint,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(_serviceMeta.icon, size: 17, color: accentFg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          r.identifier,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            color: primaryText,
                            decoration: isExcluded ? TextDecoration.lineThrough : null,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (carrierLabel != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: (carrierColor ?? secondaryText).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            NetworkPrefixUtils.providerDisplayName(carrierLabel),
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                              color: carrierColor ?? secondaryText,
                            ),
                          ),
                        ),
                      ],
                      if (isExcluded) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: secondaryText.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'EXCLUDED',
                            style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: secondaryText),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (r.label.isNotEmpty || r.meterType != null)
                    Text(
                      [if (r.label.isNotEmpty) r.label, if (r.meterType != null) r.meterType!.toUpperCase()].join(' • '),
                      style: TextStyle(fontSize: 11.5, color: secondaryText, fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Edit receiver',
              icon: Icon(LucideIcons.pencil, size: 17, color: accentFg),
              style: IconButton.styleFrom(backgroundColor: accentTint, minimumSize: const Size(34, 34)),
              visualDensity: VisualDensity.compact,
              onPressed: () => _addOrEditReceiverSheet(list, existing: r),
            ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'Delete receiver',
              icon: Icon(LucideIcons.trash2, size: 17, color: dangerFg),
              style: IconButton.styleFrom(backgroundColor: dangerFg.withValues(alpha: 0.14), minimumSize: const Size(34, 34)),
              visualDensity: VisualDensity.compact,
              onPressed: () => _deleteReceiver(list, r),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExecutionResultRow(
    _ExecutionRow row, {
    required Color primaryText,
    required Color secondaryText,
    required Color accentFg,
    required Color accentTint,
    required Color successFg,
    required Color dangerFg,
    required Color warnFg,
  }) {
    Widget statusIcon;
    switch (row.state) {
      case _RowExecState.processing:
        statusIcon = SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: accentFg));
        break;
      case _RowExecState.success:
        statusIcon = Icon(LucideIcons.checkCircle2, color: successFg, size: 24);
        break;
      case _RowExecState.failed:
        statusIcon = Icon(LucideIcons.xCircle, color: dangerFg, size: 24);
        break;
      case _RowExecState.pending:
        statusIcon = Icon(LucideIcons.clock, color: warnFg, size: 24);
        break;
      case _RowExecState.idle:
        statusIcon = Icon(LucideIcons.circle, color: secondaryText, size: 20);
        break;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          statusIcon,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.receiver.identifier,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: primaryText),
                  overflow: TextOverflow.ellipsis,
                ),
                if (row.receiver.label.isNotEmpty)
                  Text(
                    row.receiver.label,
                    style: TextStyle(fontSize: 11.5, color: secondaryText),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Tooltip(
            message: row.message,
            triggerMode: TooltipTriggerMode.tap,
            showDuration: const Duration(seconds: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.symmetric(horizontal: 24),
            preferBelow: false,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: accentTint, borderRadius: BorderRadius.circular(10)),
              child: Icon(LucideIcons.info, size: 18, color: accentFg),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatDateTime(DateTime dt) {
  final local = dt.toLocal();
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final amPm = local.hour >= 12 ? 'PM' : 'AM';
  final min = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${months[local.month - 1]} ${local.year} • $hour12:$min $amPm';
}
