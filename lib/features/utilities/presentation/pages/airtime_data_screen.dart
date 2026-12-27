import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/core/presentation/widgets/cashback_toggle_widget.dart';
import 'package:mspay/core/presentation/widgets/hot_deals_inline_section.dart';
import 'package:mspay/core/presentation/widgets/package_picker_sheet.dart';
import 'package:mspay/core/presentation/widgets/transaction_security_gate.dart';
import 'package:mspay/core/services/pricing_service.dart';
import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/network_prefix_utils.dart';
import 'package:mspay/core/utils/tx_status_helper.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';
import 'package:mspay/features/utilities/domain/repositories/vending_gateway_factory.dart';
import 'package:mspay/features/utilities/presentation/widgets/receipt_modal.dart';
import 'package:mspay/features/wallet/data/models/budget_model.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';

class AirtimeDataScreen extends StatefulWidget {
  final bool isData;
  final String? initialProvider;
  final String? initialCategory;
  final String? initialPackageId;
  final String? initialPhone;
  final double? initialAmount;
  final BudgetModel? budget;

  const AirtimeDataScreen({
    super.key,
    required this.isData,
    this.initialProvider,
    this.initialCategory,
    this.initialPackageId,
    this.initialPhone,
    this.initialAmount,
    this.budget,
  });

  @override
  State<AirtimeDataScreen> createState() => _AirtimeDataScreenState();
}

class _AirtimeDataScreenState extends State<AirtimeDataScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();

  String _selectedProvider = 'MTN';
  late bool _isDataTab;
  bool _isProcessing = false;
  bool _isLoadingPackages = false;
  bool _isLiveCatalog = false;
  bool _useCashback = false;
  String? _lastAutoOpenedPhone;
  bool _pendingAutoOpenPicker = false;
  bool _isPickerOpen = false;
  Timer? _autoOpenTimer;

  List<String> _recentNumbers = [];
  List<Map<String, dynamic>> _packages = [];
  Map<String, dynamic>? _selectedPackage;

  static const List<int> _quickAirtimeAmounts = [100, 200, 500, 1000, 2000, 5000];

  static const List<Map<String, dynamic>> _providers = [
    {'name': 'MTN', 'code': 'mtn', 'color': Color(0xFFFFCC00), 'textColor': Colors.black},
    {'name': 'Airtel', 'code': 'airtel', 'color': Color(0xFFFF0000), 'textColor': Colors.white},
    {'name': 'Glo', 'code': 'glo', 'color': Color(0xFF00C853), 'textColor': Colors.black},
    {'name': '9mobile', 'code': '9mobile', 'color': Color(0xFF006644), 'textColor': Colors.white},
    {'name': 'Smile', 'code': 'smile-direct', 'color': Color(0xFFFF6600), 'textColor': Colors.white},
  ];

  static const Map<String, List<Map<String, dynamic>>> _fallbackPackages = {
    'mtn': [
      {'name': 'MTN 500MB SME', 'base_amount': 150.0, 'code': '500', 'data_type': 'SME'},
      {'name': 'MTN 1GB Daily Plan', 'base_amount': 350.0, 'code': '1000', 'data_type': 'DIRECT'},
      {'name': 'MTN 2GB SME', 'base_amount': 600.0, 'code': '2000', 'data_type': 'SME'},
    ],
    'airtel': [
      {'name': 'Airtel 1GB Daily Plan', 'base_amount': 350.0, 'code': 'airtel-1gb', 'data_type': 'DIRECT'},
      {'name': 'Airtel 1.5GB Monthly', 'base_amount': 1000.0, 'code': 'airtel-1000', 'data_type': 'DIRECT'},
    ],
    'glo': [
      {'name': 'Glo 1GB Plan', 'base_amount': 350.0, 'code': 'glo-1gb', 'data_type': 'SME'},
      {'name': 'Glo 2.9GB Monthly', 'base_amount': 1000.0, 'code': 'glo-1000', 'data_type': 'DIRECT'},
    ],
    '9mobile': [
      {'name': '9mobile 1GB Plan', 'base_amount': 350.0, 'code': '9mobile-1gb', 'data_type': 'SME'},
    ],
    'smile-direct': [
      {'name': 'Smile 1.5GB MIDI Monthly', 'base_amount': 1250.0, 'code': '828', 'data_type': 'DIRECT'},
    ],
  };

  String get _providerCode {
    final low = _selectedProvider.trim().toLowerCase();
    if (low == 'smile') return 'smile-direct';
    return low;
  }

  String get _variationServiceType =>
      _selectedProvider.trim().toLowerCase() == 'smile' ? 'Smile' : 'Data';

  String get _pricingServiceType => _isDataTab ? _variationServiceType : 'Airtime';

  double get _rawAirtimeAmount =>
      double.tryParse(_amountController.text.replaceAll(',', '').trim()) ?? 0.0;

  double get _unitBaseAmount {
    if (_isDataTab) {
      return (_selectedPackage?['base_amount'] as num?)?.toDouble() ??
          (_selectedPackage?['amount'] as num?)?.toDouble() ??
          0.0;
    }
    return _rawAirtimeAmount;
  }

  double get _unitFinalAmount {
    if (_isDataTab) {
      return (_selectedPackage?['amount'] as num?)?.toDouble() ?? 0.0;
    }
    if (_rawAirtimeAmount <= 0) return 0.0;
    return PricingService.resolve(
      basePrice: _rawAirtimeAmount,
      serviceType: 'Airtime',
      serviceId: _providerCode,
      packageCode: '*',
    ).finalPrice;
  }

  double get _unitCashback {
    if (_isDataTab) {
      return (_selectedPackage?['cashback_amount'] as num?)?.toDouble() ?? 0.0;
    }
    if (_rawAirtimeAmount <= 0) return 0.0;
    return PricingService.resolve(
      basePrice: _rawAirtimeAmount,
      serviceType: 'Airtime',
      serviceId: _providerCode,
      packageCode: '*',
    ).cashbackAmount;
  }

  @override
  void initState() {
    super.initState();
    _isDataTab = widget.isData;
    PricingService.init();
    if (widget.initialProvider != null &&
        _providers.any((p) => p['name'].toString().toLowerCase() == widget.initialProvider!.toLowerCase())) {
      _selectedProvider = _providers
          .firstWhere((p) => p['name'].toString().toLowerCase() == widget.initialProvider!.toLowerCase())['name']
          .toString();
    }
    if (widget.initialPhone != null && widget.initialPhone!.trim().isNotEmpty) {
      final cleaned = widget.initialPhone!.trim();
      _phoneController.text = cleaned;
      // Avoid ambushing users with a modal when arriving via pre-filled deep link.
      _lastAutoOpenedPhone = NetworkPrefixUtils.toLocalNumber(cleaned);
    }
    if (!_isDataTab && widget.initialAmount != null && widget.initialAmount! > 0) {
      _amountController.text = widget.initialAmount! == widget.initialAmount!.roundToDouble()
          ? widget.initialAmount!.toStringAsFixed(0)
          : widget.initialAmount!.toStringAsFixed(2);
    }
    if (_isDataTab) {
      _fetchPackages(preferredCode: widget.initialPackageId);
    }
    _phoneController.addListener(_onPhoneChanged);
    _amountController.addListener(_onAmountChanged);
    _loadRecentNumbers();
  }

  void _onAmountChanged() {
    if (mounted && !_isDataTab) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _autoOpenTimer?.cancel();
    _phoneController.removeListener(_onPhoneChanged);
    _phoneController.dispose();
    _amountController.removeListener(_onAmountChanged);
    _amountController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _applyPricingToFallback(
    List<Map<String, dynamic>> raw,
    String serviceType,
    String providerCode,
  ) {
    return raw.map((pkg) {
      final base = (pkg['base_amount'] as num?)?.toDouble() ?? 0.0;
      final code = (pkg['code'] ?? '').toString();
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

  /// Uses the exact same PackageCatalogService + PricingService pipeline as Bulk Subscriptions.
  Future<void> _fetchPackages({String? preferredCode}) async {
    final targetProvider = _selectedProvider;
    final targetCode = _providerCode;
    final targetService = _variationServiceType;
    final matchCode = preferredCode ?? _selectedPackage?['code']?.toString();

    final fallback = _applyPricingToFallback(
      _fallbackPackages[targetCode] ?? const [],
      targetService,
      targetCode,
    );

    if (mounted) {
      setState(() {
        _isLoadingPackages = true;
        _isLiveCatalog = false;
        _packages = fallback;
        _selectedPackage = matchCode != null
            ? (fallback.where((p) => p['code'] == matchCode).firstOrNull ??
                HotDealCurator.curate(fallback, serviceHint: targetService, maxCount: 1).firstOrNull?.raw ??
                (fallback.isNotEmpty ? fallback.first : null))
            : (HotDealCurator.curate(fallback, serviceHint: targetService, maxCount: 1).firstOrNull?.raw ??
                (fallback.isNotEmpty ? fallback.first : null));
      });
    }

    try {
      await PricingService.refresh();
      final live = await VtPassService.fetchVariations(targetCode, targetService);
      if (!mounted || targetProvider != _selectedProvider) return;
      if (live != null && live.isNotEmpty) {
        final mapped = live
            .map<Map<String, dynamic>>((v) => {
                  'name': v['name'].toString(),
                  'code': v['variation_code'].toString(),
                  'base_amount': (v['base_amount'] as num?)?.toDouble() ??
                      (v['variation_amount'] as num).toDouble(),
                  'amount': (v['variation_amount'] as num).toDouble(),
                  'cashback_amount': (v['cashback_amount'] as num?)?.toDouble() ?? 0.0,
                  'data_type': (v['data_type'] ?? '').toString(),
                })
            .toList()
          ..sort((a, b) => (a['amount'] as num).compareTo(b['amount'] as num));

        final matchedLive = matchCode != null
            ? mapped.where((p) => p['code'] == matchCode).firstOrNull
            : null;
        final topHot = HotDealCurator.curate(mapped, serviceHint: targetService, maxCount: 1).firstOrNull?.raw;
        setState(() {
          _packages = mapped;
          _selectedPackage = matchedLive ?? topHot ?? mapped.first;
          _isLiveCatalog = true;
        });
      }
    } catch (e) {
      debugPrint('AirtimeDataScreen fetchPackages error: $e');
    } finally {
      if (mounted && targetProvider == _selectedProvider) {
        setState(() => _isLoadingPackages = false);
        if (_pendingAutoOpenPicker && _isDataTab && !_isPickerOpen) {
          _pendingAutoOpenPicker = false;
          _autoOpenTimer?.cancel();
          _autoOpenTimer = Timer(const Duration(milliseconds: 220), () {
            if (mounted && _isDataTab && !_isPickerOpen) {
              _openPackagePicker();
            }
          });
        }
      }
    }
  }

  Future<void> _openPackagePicker() async {
    if (_isPickerOpen) return;
    if (_packages.isEmpty && !_isLoadingPackages) {
      await _fetchPackages();
    }
    if (!mounted || _packages.isEmpty) return;
    FocusScope.of(context).unfocus();
    _isPickerOpen = true;
    try {
      final picked = await PackagePickerSheet.show(
        context,
        title: '$_selectedProvider Data Packages',
        packages: _packages,
        selectedCode: _selectedPackage?['code']?.toString(),
      );
      if (picked != null && mounted) {
        setState(() => _selectedPackage = picked);
      }
    } finally {
      _isPickerOpen = false;
    }
  }

  void _onPhoneChanged() {
    final local = NetworkPrefixUtils.toLocalNumber(_phoneController.text.trim());
    bool providerChanged = false;

    if (_selectedProvider.toLowerCase() != 'smile' && local.length >= 4) {
      final detectedCode = NetworkPrefixUtils.detectNetworkCode(local);
      if (detectedCode != null) {
        final match = _providers.where((p) => p['code'] == detectedCode).firstOrNull;
        if (match != null) {
          final detectedName = match['name'].toString();
          if (detectedName != _selectedProvider) {
            providerChanged = true;
            setState(() => _selectedProvider = detectedName);
            if (_isDataTab) {
              _fetchPackages();
            }
          }
        }
      }
    }

    if (!_isDataTab) return;

    final isComplete = RegExp(r'^0\d{10}$').hasMatch(local);
    if (!isComplete) {
      _autoOpenTimer?.cancel();
      _pendingAutoOpenPicker = false;
      if (local.length < 11) {
        _lastAutoOpenedPhone = null;
      }
      return;
    }

    if (_lastAutoOpenedPhone == local || _isPickerOpen) return;
    _lastAutoOpenedPhone = local;
    FocusScope.of(context).unfocus();

    if (providerChanged || _isLoadingPackages) {
      _pendingAutoOpenPicker = true;
      return;
    }

    _autoOpenTimer?.cancel();
    _autoOpenTimer = Timer(const Duration(milliseconds: 280), () {
      if (mounted && _isDataTab && !_isPickerOpen) {
        _openPackagePicker();
      }
    });
  }

  Future<void> _loadRecentNumbers() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _recentNumbers = prefs.getStringList('recent_phone_numbers') ?? [];
      });
    }
  }

  Future<void> _saveRecentNumber(String phone, String provider) async {
    final prefs = await SharedPreferences.getInstance();
    final record = '$phone:$provider';
    List<String> list = prefs.getStringList('recent_phone_numbers') ?? [];
    list.removeWhere((item) => item.startsWith('$phone:'));
    list.insert(0, record);
    if (list.length > 5) list = list.sublist(0, 5);
    await prefs.setStringList('recent_phone_numbers', list);
    if (mounted) {
      setState(() => _recentNumbers = list);
    }
  }

  Future<void> _processPayment(WalletProvider walletProvider) async {
    if (!ProviderRouterService.isVendingEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Vending operations are currently toggled OFF by the administrator.'),
          backgroundColor: AppColors.errorRed,
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;
    if (_isDataTab && _selectedPackage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.trRead('select_data_pkg_first'))),
      );
      return;
    }

    final double baseAmount = _unitBaseAmount;
    final double amount = _unitFinalAmount;
    final String? packageCode = _isDataTab ? _selectedPackage!['code']?.toString() : null;
    final String? packageName = _isDataTab ? _selectedPackage!['name']?.toString() : null;

    final double cashbackApplied = _useCashback
        ? (amount < walletProvider.cashbackBalance ? amount : walletProvider.cashbackBalance)
        : 0.0;
    final double walletDeduction = amount - cashbackApplied;

    if (widget.budget != null) {
      if (walletDeduction > widget.budget!.amount) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.trRead('insufficient_budget_bal'))),
        );
        return;
      }
    } else if (walletDeduction > walletProvider.balance) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.trRead('insufficient_wallet_bal'))),
      );
      return;
    }

    final recipientText = _phoneController.text.trim();
    final reasonText = widget.budget != null
        ? (_useCashback && cashbackApplied > 0
            ? 'Authorize ${_isDataTab ? 'data subscription' : 'airtime purchase'} of ${CurrencyFormatter.format(walletDeduction)} (Subsidized by ${CurrencyFormatter.format(cashbackApplied)} cashback) from budget ${widget.budget!.title}'
            : 'Authorize ${_isDataTab ? 'data subscription' : 'airtime purchase'} of ${CurrencyFormatter.format(amount)} from budget ${widget.budget!.title}')
        : (_useCashback && cashbackApplied > 0
            ? 'Authorize ${_isDataTab ? 'data subscription' : 'airtime purchase'} of ${CurrencyFormatter.format(walletDeduction)} (Subsidized by ${CurrencyFormatter.format(cashbackApplied)} cashback) to $recipientText'
            : 'Authorize ${_isDataTab ? 'data subscription' : 'airtime purchase'} of ${CurrencyFormatter.format(amount)} to $recipientText');

    final authorized = await TransactionSecurityGate.authorize(
      context,
      reason: reasonText,
    );
    if (!authorized || !mounted) return;

    setState(() => _isProcessing = true);
    BrandedLoadingOverlay.show(
      context,
      message: _isDataTab
          ? 'Processing data subscription...'
          : 'Processing airtime top-up...',
      progress: 0.22,
    );

    try {
      String formattedPhone = recipientText.replaceAll(' ', '');
      if (formattedPhone.startsWith('+234')) {
        formattedPhone = '0${formattedPhone.substring(4)}';
      } else if (formattedPhone.startsWith('234') && formattedPhone.length == 13) {
        formattedPhone = '0${formattedPhone.substring(3)}';
      }

      final activeGatewayName = ProviderRouterService.activeVendingGateway;
      final gateway = VendingGatewayFactory.getGateway();
      final purchaseResult = await gateway.purchaseProduct(
        provider: _selectedProvider,
        serviceType: _isDataTab ? 'Data' : 'Airtime',
        amount: baseAmount,
        phone: formattedPhone,
        variationCode: packageCode,
      );

      if (!mounted) return;

      final String serviceTitle = _isDataTab
          ? '$_selectedProvider Data Purchase'
          : '$_selectedProvider Airtime';
      final String serviceDetail = _isDataTab
          ? '${packageName ?? 'Data Bundle'} for $recipientText'
          : 'Top-up for $recipientText';
      final String effectiveTitle = widget.budget != null ? widget.budget!.title : serviceTitle;
      final String effectiveDetail = widget.budget != null
          ? '$serviceDetail (Paid from Budget: ${widget.budget!.title})'
          : (_useCashback && cashbackApplied > 0
              ? '$serviceDetail (Cashback Applied: ${CurrencyFormatter.format(cashbackApplied)})'
              : serviceDetail);

      // 1) Immediate confirmed success
      if (purchaseResult.success) {
        BrandedLoadingOverlay.update(
          context,
          message: 'Finalizing receipt...',
          progress: 0.88,
        );
        final ok = await walletProvider.payBill(
          amount: amount,
          serviceName: effectiveTitle,
          billDetails: effectiveDetail,
          category: TransactionCategory.bills,
          gateway: activeGatewayName,
          vendorReference: purchaseResult.transactionId,
          baseAmount: baseAmount,
          serviceType: _pricingServiceType.toLowerCase(),
          providerName: _providerCode,
          packageCode: packageCode,
          cashbackApplied: cashbackApplied,
          isBudgetExecution: widget.budget != null,
          budgetId: widget.budget?.id,
        );

        if (ok && widget.budget == null) {
          final earnedPoints = (amount * walletProvider.pointsRate).toInt();
          if (earnedPoints > 0) {
            await walletProvider.addLoyaltyPoints(earnedPoints);
          }
        }

        if (!mounted) return;
        setState(() => _isProcessing = false);

        if (ok) {
          await BrandedLoadingOverlay.showSuccess(
            context,
            message: 'Payment successful!',
          );
          if (!mounted) return;
          _saveRecentNumber(recipientText, _selectedProvider);
          await showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => ReceiptModal(
              serviceTitle: _isDataTab ? 'Mobile Data' : 'Airtime Top-up',
              recipient: recipientText,
              amount: amount,
              transactionId: purchaseResult.transactionId ?? 'REF-OK',
              providerName: _selectedProvider,
              popParentOnDone: false,
            ),
          );
          if (mounted) Navigator.of(context).pop();
        } else {
          BrandedLoadingOverlay.hide(context);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Order completed, but failed to sync wallet balance. Pull to refresh.'),
              backgroundColor: AppColors.errorRed,
            ),
          );
        }
        return;
      }

      // 2) Accepted by provider (e.g. ClubKonnect ORDER_RECEIVED / ORDER_PROCESSING)
      if (purchaseResult.isPending) {
        final orderId = purchaseResult.transactionId?.trim();
        // Record pending debit FIRST so requery finds the transaction even for non-admin users
        // and the order is safely tracked even if the user closes the app immediately.
        await walletProvider.logPendingTransaction(
          amount: amount,
          serviceName: effectiveTitle,
          billDetails: effectiveDetail,
          category: TransactionCategory.bills,
          gateway: activeGatewayName,
          errorReason: purchaseResult.error ?? 'Accepted by provider — awaiting confirmation.',
          vendorReference: orderId,
          baseAmount: baseAmount,
          serviceType: _pricingServiceType.toLowerCase(),
          providerName: _providerCode,
          packageCode: packageCode,
          cashbackApplied: cashbackApplied,
          isBudgetExecution: widget.budget != null,
          budgetId: widget.budget?.id,
        );

        final confirm = await quickConfirmPending(
          context,
          vendorReference: orderId,
          requeryFn: (ref) => walletProvider.requeryTransaction(ref, syncAfter: false),
        );
        final resolvedSuccess = confirm.isSuccess;
        final resolvedFailed = confirm.isFailed;
        final finalRemark = confirm.remark;

        if (!mounted) return;
        setState(() => _isProcessing = false);

        if (resolvedFailed) {
          BrandedLoadingOverlay.hide(context);
          await FailureDialog.show(
            context,
            title: 'Payment Failed',
            message: finalRemark ?? 'The provider could not complete this order. Our support team has logged it for review/refund.',
            ticketId: orderId ?? '#PENDING',
          );
          if (mounted) Navigator.of(context).pop();
        } else {
          if (resolvedSuccess) {
            await BrandedLoadingOverlay.showSuccess(
              context,
              message: 'Payment successful!',
            );
          } else {
            BrandedLoadingOverlay.hide(context);
          }
          if (!mounted) return;
          _saveRecentNumber(recipientText, _selectedProvider);
          await showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => ReceiptModal(
              serviceTitle: _isDataTab ? 'Mobile Data' : 'Airtime Top-up',
              recipient: recipientText,
              amount: amount,
              transactionId: orderId ?? 'PROCESSING',
              providerName: _selectedProvider,
              isProcessing: !resolvedSuccess,
              statusSubtitle: resolvedSuccess
                  ? (finalRemark ?? 'Confirmed delivered by operator.')
                  : 'Order accepted by $_selectedProvider and awaiting final operator confirmation. You can tap "Check Status Now" below or view it in History.',
              onCheckStatus: (!resolvedSuccess && orderId != null && orderId.isNotEmpty)
                  ? () => walletProvider.requeryTransaction(orderId)
                  : null,
              popParentOnDone: false,
            ),
          );
          if (mounted) Navigator.of(context).pop();
        }
        return;
      }

      // 3) Definite failure (no wallet debit; skip duplicate UI row when server auto-reversed)
      final errorMsg = purchaseResult.error ?? 'Transaction failed. Please try again.';
      final ticketId = await walletProvider.logFailedTransaction(
        amount: amount,
        serviceName: serviceTitle,
        billDetails: serviceDetail,
        category: TransactionCategory.bills,
        gateway: activeGatewayName,
        errorReason: errorMsg,
        vendorReference: purchaseResult.transactionId,
        skipTransactionInsert: purchaseResult.autoRefunded ||
            purchaseResult.serverDebited ||
            (purchaseResult.responseCode?.startsWith('HTTP_') == true),
        existingTransactionId: purchaseResult.dbTransactionId,
      );

      if (!mounted) return;
      BrandedLoadingOverlay.hide(context);
      setState(() => _isProcessing = false);

      await FailureDialog.show(
        context,
        title: 'Payment Failed',
        message: errorMsg,
        ticketId: ticketId ?? '#TKT-UNKNOWN',
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      debugPrint('AirtimeDataScreen unexpected checkout error: $e');
      if (mounted) {
        BrandedLoadingOverlay.hide(context);
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Checkout interrupted: $e'),
            backgroundColor: AppColors.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        BrandedLoadingOverlay.hide(context);
        if (_isProcessing) setState(() => _isProcessing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletProvider = Provider.of<WalletProvider>(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final double totalAmount = _unitFinalAmount;
    final double cashbackEarned = _unitCashback;
    final double cashbackApplied = _useCashback
        ? (totalAmount < walletProvider.cashbackBalance ? totalAmount : walletProvider.cashbackBalance)
        : 0.0;
    final double walletDeduction = (totalAmount - cashbackApplied).clamp(0.0, double.infinity);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isDataTab ? context.tr('buy_data') : context.tr('buy_airtime')),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            if (widget.budget != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.accentLime.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.briefcase, color: AppColors.primaryForest),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Paying from budget: ${widget.budget!.title} (Available: ${CurrencyFormatter.format(widget.budget!.amount)})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppColors.primaryForest,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (!ProviderRouterService.isVendingEnabled)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade700),
                ),
                child: const Row(
                  children: [
                    Icon(LucideIcons.alertTriangle, color: Colors.amber),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Vending operations are temporarily under maintenance by system administrator. Purchases will be rejected until an active provider is activated.',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),

            // Toggle Slider (Airtime vs Mobile Data)
            Container(
              color: AppColors.primaryForest,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _isDataTab = false),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: !_isDataTab ? AppColors.accentLime : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            context.tr('airtime_tab'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: !_isDataTab ? AppColors.textDark : Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          setState(() => _isDataTab = true);
                          _fetchPackages();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: _isDataTab ? AppColors.accentLime : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            context.tr('data_tab'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _isDataTab ? AppColors.textDark : Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('select_network'),
                      style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 64,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: _providers.length,
                        itemBuilder: (context, index) {
                          final p = _providers[index];
                          final isSelected = _selectedProvider == p['name'];
                          return Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: GestureDetector(
                              onTap: () {
                                setState(() => _selectedProvider = p['name'].toString());
                                if (_isDataTab) {
                                  _fetchPackages();
                                }
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 85,
                                height: 60,
                                decoration: BoxDecoration(
                                  color: p['color'] as Color,
                                  borderRadius: BorderRadius.circular(12),
                                  border: isSelected
                                      ? Border.all(
                                          color: isDark ? Colors.white : AppColors.primaryForest,
                                          width: 3,
                                        )
                                      : Border.all(color: Colors.transparent),
                                ),
                                child: Center(
                                  child: Text(
                                    p['name'].toString(),
                                    style: TextStyle(
                                      color: p['textColor'] as Color,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    if (_recentNumbers.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        context.tr('recent_recipients'),
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppColors.textGrey,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 38,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: _recentNumbers.length,
                          itemBuilder: (context, index) {
                            final parts = _recentNumbers[index].split(':');
                            final phone = parts[0];
                            final provider = parts.length > 1 ? parts[1] : _selectedProvider;
                            final provInfo = _providers.firstWhere(
                              (p) => p['name'] == provider,
                              orElse: () => _providers.first,
                            );
                            final pColor = provInfo['color'] as Color;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ActionChip(
                                label: Text(
                                  phone,
                                  style: TextStyle(
                                    color: isDark ? Colors.white : AppColors.textDark,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                backgroundColor: pColor.withValues(alpha: 0.12),
                                side: BorderSide(color: pColor.withValues(alpha: 0.4)),
                                onPressed: () {
                                  setState(() {
                                    _phoneController.text = phone;
                                    _selectedProvider = provInfo['name'].toString();
                                  });
                                  if (_isDataTab) _fetchPackages();
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 22),

                    // Phone Number Input
                    TextFormField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      maxLength: 14,
                      decoration: InputDecoration(
                        labelText: _selectedProvider.toLowerCase() == 'smile'
                            ? 'Smile Account / Phone Number'
                            : context.tr('phone_number'),
                        hintText: 'e.g. 08031234567 or +2348031234567',
                        prefixIcon: const Icon(LucideIcons.phone),
                        counterText: '',
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Please enter a phone number';
                        }
                        final cleaned = val.trim().replaceAll(' ', '');
                        if (cleaned.startsWith('+234') && cleaned.length == 14) return null;
                        if (cleaned.length == 11 && RegExp(r'^\d+$').hasMatch(cleaned)) return null;
                        return 'Enter a valid 11-digit or +234 phone number';
                      },
                    ),

                    const SizedBox(height: 22),

                    if (!_isDataTab) ...[
                      Text(
                        context.tr('enter_amount'),
                        style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _quickAirtimeAmounts.map((amt) {
                          final active = _amountController.text.trim() == '$amt';
                          return ChoiceChip(
                            showCheckmark: false,
                            label: Text('₦$amt'),
                            selected: active,
                            onSelected: (_) => setState(() => _amountController.text = '$amt'),
                            selectedColor: AppColors.primaryForest,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.grey.shade100,
                            labelStyle: TextStyle(
                              color: active
                                  ? Colors.white
                                  : (isDark ? Colors.white70 : AppColors.textDark),
                              fontWeight: FontWeight.w600,
                            ),
                            side: BorderSide.none,
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _amountController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Airtime Amount (₦)',
                          hintText: 'Enter top-up amount',
                          prefixIcon: const Icon(LucideIcons.banknote),
                          helperText: (_rawAirtimeAmount > 0 &&
                                  (_unitFinalAmount > _rawAirtimeAmount || cashbackEarned > 0))
                              ? 'You pay ${CurrencyFormatter.format(_unitFinalAmount)}${cashbackEarned > 0 ? ' • +${CurrencyFormatter.format(cashbackEarned)} Cashback' : ''}'
                              : null,
                        ),
                        validator: (val) {
                          final parsedVal = int.tryParse((val ?? '').trim());
                          if (parsedVal == null) return 'Please enter a valid amount';
                          if (parsedVal < 50) return 'Minimum recharge is ₦50';
                          if (parsedVal > 200000) return 'Maximum recharge is ₦200,000';
                          return null;
                        },
                      ),
                    ] else ...[
                      HotDealsInlineSection(
                        packages: _packages,
                        selectedPackage: _selectedPackage,
                        isLoading: _isLoadingPackages,
                        isLiveCatalog: _isLiveCatalog,
                        serviceHint: _variationServiceType,
                        onSelectPackage: (pkg) => setState(() => _selectedPackage = pkg),
                        onBrowseAll: _openPackagePicker,
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.only(left: 20, right: 20, bottom: 20, top: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            border: Border(
              top: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CashbackToggleWidget(
                totalAmount: totalAmount,
                cashbackBalance: walletProvider.cashbackBalance,
                value: _useCashback,
                onChanged: (val) => setState(() => _useCashback = val),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _isProcessing ? null : () => _processPayment(walletProvider),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                  ),
                  child: _isProcessing
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(LucideIcons.shoppingBag),
                            const SizedBox(width: 8),
                            Text(
                              _isDataTab
                                  ? context.tr('buy_bundle_btn', {'amt': CurrencyFormatter.format(walletDeduction)})
                                  : context.tr('pay_airtime_btn', {'amt': CurrencyFormatter.format(walletDeduction)}),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  context.tr('available_balance_label', {'amt': CurrencyFormatter.format(walletProvider.balance)}),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textGrey,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
