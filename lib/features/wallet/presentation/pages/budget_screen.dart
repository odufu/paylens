import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/coachmark_modal.dart';
import 'package:mspay/core/presentation/widgets/hot_deals_inline_section.dart';
import 'package:mspay/core/presentation/widgets/package_picker_sheet.dart';
import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/network_prefix_utils.dart';
import 'package:mspay/core/utils/tx_status_helper.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/wallet/data/models/budget_model.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/utilities/data/datasources/vtpass_service.dart';
import 'package:mspay/features/utilities/presentation/widgets/receipt_modal.dart';
import 'package:mspay/features/utilities/presentation/pages/airtime_data_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/electricity_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/cable_tv_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/waec_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/jamb_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/betting_screen.dart';

class BudgetScreen extends StatefulWidget {
  final bool isActive;
  final bool autoStartTour;
  final int tourRequestId;

  const BudgetScreen({
    super.key,
    this.isActive = true,
    this.autoStartTour = true,
    this.tourRequestId = 0,
  });

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  final GlobalKey _summaryKey = GlobalKey();
  final GlobalKey _addBudgetKey = GlobalKey();
  final GlobalKey _listKey = GlobalKey();
  Timer? _tourTimer;
  bool _openedSheetFromTour = false;

  @override
  void initState() {
    super.initState();
    if (widget.isActive && widget.autoStartTour) {
      _scheduleTourCheck();
    }
  }

  @override
  void didUpdateWidget(covariant BudgetScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive) {
      _tourTimer?.cancel();
      CoachmarkModal.dismissActive(markSessionDismissed: false);
    } else if ((!oldWidget.isActive && widget.isActive) ||
        (widget.isActive && oldWidget.tourRequestId != widget.tourRequestId)) {
      if (widget.autoStartTour) {
        _scheduleTourCheck();
      }
    }
  }

  void _scheduleTourCheck() {
    _tourTimer?.cancel();
    _tourTimer = Timer(const Duration(milliseconds: 480), () {
      if (!mounted || !widget.isActive) return;
      final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
      if (!isCurrentRoute) return;
      _showBudgetTour(forceShow: false);
    });
  }

  @override
  void dispose() {
    _tourTimer?.cancel();
    super.dispose();
  }

  void _showBudgetTour({bool forceShow = false}) {
    if (!mounted || !widget.isActive) return;
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (!isCurrentRoute) return;

    final hasActiveBudgets = Provider.of<WalletProvider>(context, listen: false)
        .budgets
        .any((b) => b.status == 'active');

    CoachmarkModal.showTour(
      context,
      tipId: 'budgeting_tour',
      forceShow: forceShow,
      steps: [
        CoachmarkStep(
          targetKey: _summaryKey,
          badge: '1 / ${hasActiveBudgets ? 3 : 2}',
          title: context.trRead('budget_tour_1_title'),
          message: context.trRead('budget_tour_1_body'),
          placement: CoachmarkPlacement.bottom,
        ),
        CoachmarkStep(
          targetKey: _addBudgetKey,
          badge: '2 / ${hasActiveBudgets ? 3 : 2}',
          title: context.trRead('budget_tour_2_title'),
          message: context.trRead('budget_tour_2_body'),
          placement: CoachmarkPlacement.bottom,
          allowTargetTap: true,
        ),
        if (hasActiveBudgets)
          CoachmarkStep(
            targetKey: _listKey,
            badge: '3 / 3',
            title: context.trRead('budget_tour_3_title'),
            message: context.trRead('budget_tour_3_body'),
            placement: CoachmarkPlacement.top,
          ),
      ],
    );
  }

  void _showCreateBudgetSheet(BuildContext context, WalletProvider walletProvider) {
    final startSheetTour = CoachmarkModal.activeTipId == 'budgeting_tour' || !_openedSheetFromTour;
    if (CoachmarkModal.activeTipId == 'budgeting_tour') {
      _openedSheetFromTour = true;
      CoachmarkModal.dismissActive(markSessionDismissed: true);
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CreateBudgetSheet(
        walletProvider: walletProvider,
        startTour: startSheetTour,
      ),
    );
  }

  Future<void> _handleExecuteManual(BuildContext context, WalletProvider walletProvider, BudgetModel budget) async {
    if (!budget.isAutomatic) {
      Widget targetScreen;
      switch (budget.serviceType) {
        case 'Airtime':
          targetScreen = AirtimeDataScreen(isData: false, budget: budget);
          break;
        case 'Data':
          targetScreen = AirtimeDataScreen(isData: true, budget: budget);
          break;
        case 'Cable TV':
          targetScreen = CableTvScreen(budget: budget);
          break;
        case 'Electricity':
          targetScreen = ElectricityScreen(budget: budget);
          break;
        case 'Betting':
          targetScreen = BettingScreen(budget: budget);
          break;
        case 'WAEC':
          targetScreen = WaecScreen(budget: budget);
          break;
        case 'JAMB':
          targetScreen = JambScreen(budget: budget);
          break;
        default:
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Unknown service type for budget.')),
          );
          return;
      }

      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => targetScreen),
      );
      return;
    }

    if (budget.target == null || budget.target!.isEmpty || budget.providerName == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Target details are incomplete. Please edit or recreate budget.')),
      );
      return;
    }

    final double spendAmount = budget.subscriptionCost ?? budget.amount;

    if (spendAmount > budget.amount) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Budget balance is insufficient for this subscription. Please cancel and recreate.')),
      );
      return;
    }

    final bool confirm = await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Subscription'),
        content: Text('Do you want to execute subscription for ${budget.title} now? ${CurrencyFormatter.format(spendAmount)} will be paid and deducted from this budget.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Pay Now')),
        ],
      ),
    ) ?? false;

    if (!confirm) return;

    BrandedLoadingOverlay.show(context, message: 'Executing subscription...', progress: 0.25);

    final purchaseResult = await VtPassService.purchaseProduct(
      serviceType: budget.serviceType,
      target: budget.target!,
      amount: spendAmount,
      providerName: budget.providerName,
      variationCode: budget.variationCode,
      budgetId: budget.id,
    );

    if (context.mounted) {
      final activeGw = ProviderRouterService.activeVendingGateway;
      final gwName = activeGw.toLowerCase() == 'vtpass' ? 'VTPass' : 'ClubKonnect';
      if (purchaseResult.success) {
        BrandedLoadingOverlay.update(context, message: 'Finalizing receipt...', progress: 0.88);
        final paySuccess = await walletProvider.payBill(
          amount: spendAmount,
          serviceName: budget.title,
          billDetails: 'Budget Vending: ${budget.serviceType} • Target: ${budget.target}',
          category: TransactionCategory.bills,
          gateway: gwName,
          vendorReference: purchaseResult.transactionId,
          baseAmount: spendAmount,
          serviceType: budget.serviceType,
          providerName: budget.providerName,
          packageCode: budget.variationCode,
          isBudgetExecution: true,
          budgetId: budget.id,
        );

        if (paySuccess && context.mounted) {
          await BrandedLoadingOverlay.showSuccess(context, message: 'Subscription paid!');
          if (context.mounted) {
            ReceiptModal.show(
              context,
              serviceTitle: budget.title,
              recipient: budget.target!,
              amount: spendAmount,
              transactionId: purchaseResult.transactionId ?? 'CK-BUDGET',
              providerName: budget.providerName ?? 'Service',
              token: purchaseResult.carddetails ?? purchaseResult.token,
              popParentOnDone: false,
            );
          }
        } else if (context.mounted) {
          BrandedLoadingOverlay.hide(context);
        }
      } else if (purchaseResult.isPending) {
        final orderId = purchaseResult.transactionId?.trim();
        await walletProvider.logPendingTransaction(
          amount: spendAmount,
          serviceName: budget.title,
          billDetails: 'Budget Vending: ${budget.serviceType} • Target: ${budget.target}',
          category: TransactionCategory.bills,
          gateway: gwName,
          errorReason: purchaseResult.error ?? 'Accepted by provider — awaiting confirmation.',
          vendorReference: orderId,
          baseAmount: spendAmount,
          serviceType: budget.serviceType,
          providerName: budget.providerName,
          packageCode: budget.variationCode,
          isBudgetExecution: true,
          budgetId: budget.id,
        );
        if (!context.mounted) return;
        final confirm = await quickConfirmPending(
          context,
          vendorReference: orderId,
          requeryFn: (ref) => walletProvider.requeryTransaction(ref, syncAfter: false),
        );
        if (!context.mounted) return;
        if (confirm.isFailed) {
          BrandedLoadingOverlay.hide(context);
          await FailureDialog.show(
            context,
            title: 'Subscription Failed',
            message: confirm.remark ?? purchaseResult.error ?? 'Provider declined this order.',
            ticketId: orderId ?? '#PENDING',
          );
        } else {
          if (confirm.isSuccess) {
            await BrandedLoadingOverlay.showSuccess(context, message: 'Subscription paid!');
          } else {
            BrandedLoadingOverlay.hide(context);
          }
          if (context.mounted) {
            ReceiptModal.show(
              context,
              serviceTitle: budget.title,
              recipient: budget.target!,
              amount: spendAmount,
              transactionId: orderId ?? 'PROCESSING',
              providerName: budget.providerName ?? 'Service',
              token: confirm.carddetails ?? confirm.token,
              isProcessing: !confirm.isSuccess,
              statusSubtitle: confirm.isSuccess
                  ? (confirm.remark ?? 'Confirmed delivered by operator.')
                  : 'Order accepted and awaiting final operator confirmation. Tap "Check Status Now" below or check History.',
              onCheckStatus: (!confirm.isSuccess && orderId != null && orderId.isNotEmpty)
                  ? () => walletProvider.requeryTransaction(orderId)
                  : null,
              popParentOnDone: false,
            );
          }
        }
      } else {
        BrandedLoadingOverlay.hide(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(purchaseResult.error ?? 'Vending failed. Please try again.')),
        );
      }
    }
  }

  Future<void> _handleCancelBudget(BuildContext context, WalletProvider walletProvider, BudgetModel budget) async {
    final preview = walletProvider.previewBudgetUnlock(budget.amount);
    final feePct = preview['feePct'] ?? 0.0;
    final fee = preview['fee'] ?? 0.0;
    final refund = preview['refund'] ?? budget.amount;

    final bool confirm = await showDialog(
      context: context,
      builder: (context) {
        final isDarkDialog = Theme.of(context).brightness == Brightness.dark;
        final accentDialog = isDarkDialog ? const Color(0xFF4ADE80) : AppColors.primaryForest;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Unlock Budget'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Unlock "${budget.title}"?'),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (fee > 0 ? AppColors.errorRed : accentDialog).withValues(alpha: isDarkDialog ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Locked Amount: ${CurrencyFormatter.format(budget.amount)}', style: const TextStyle(fontSize: 13)),
                    if (fee > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Early Unlock Deduction (${feePct.toStringAsFixed(feePct == feePct.roundToDouble() ? 0 : 2)}%): -${CurrencyFormatter.format(fee)}',
                        style: TextStyle(
                          fontSize: 13,
                          color: isDarkDialog ? const Color(0xFFF87171) : AppColors.errorRed,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const Divider(height: 14),
                    Text(
                      'Returned to Wallet: ${CurrencyFormatter.format(refund)}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: accentDialog),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep Locked')),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.errorRed, foregroundColor: Colors.white),
              child: const Text('Unlock Now'),
            ),
          ],
        );
      },
    ) ?? false;

    if (!confirm) return;

    final success = await walletProvider.cancelBudget(budget.id);
    if (success && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            fee > 0
                ? 'Unlocked! ${CurrencyFormatter.format(refund)} returned (${CurrencyFormatter.format(fee)} unlock fee applied).'
                : 'Budget cancelled and funds unlocked successfully!',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletProvider = Provider.of<WalletProvider>(context);
    final activeBudgets = walletProvider.budgets.where((b) => b.status == 'active').toList();
    final completedBudgets = walletProvider.budgets.where((b) => b.status == 'completed' || b.status == 'cancelled').toList();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentFg = isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest;
    final dangerFg = isDark ? const Color(0xFFF87171) : AppColors.errorRed;
    final warnFg = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    final primaryText = isDark ? const Color(0xFFF3F6F8) : AppColors.textDark;
    final secondaryText = isDark ? const Color(0xFFA8B5BE) : AppColors.textGrey;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('budget_screen_title')),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: context.tr('help_tour'),
            icon: const Icon(LucideIcons.helpCircle),
            onPressed: () => _showBudgetTour(forceShow: true),
          ),
        ],
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 960),
          child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Container(
                key: _summaryKey,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primaryForest, Color(0xFF003320)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primaryForest.withValues(alpha: 0.3),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    )
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          context.tr('total_locked_budgets'),
                          style: const TextStyle(
                            color: AppColors.textLightGrey,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.5,
                          ),
                        ),
                        Icon(LucideIcons.lock, color: AppColors.accentLime.withValues(alpha: 0.8), size: 18),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      CurrencyFormatter.format(walletProvider.lockedBudgetBalance),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr('available_balance'),
                              style: const TextStyle(color: AppColors.textLightGrey, fontSize: 12),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              CurrencyFormatter.format(walletProvider.availableBalance),
                              style: const TextStyle(color: AppColors.accentLime, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              context.tr('total_balance'),
                              style: const TextStyle(color: AppColors.textLightGrey, fontSize: 12),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              CurrencyFormatter.format(walletProvider.availableBalance + walletProvider.lockedBudgetBalance),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ],
                    )
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Row(
                key: _listKey,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      context.tr('active_locked_budgets'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton.icon(
                    key: _addBudgetKey,
                    onPressed: () => _showCreateBudgetSheet(context, walletProvider),
                    style: TextButton.styleFrom(
                      foregroundColor: accentFg,
                      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    icon: const Icon(LucideIcons.plus, size: 17),
                    label: Text(context.tr('add_budget')),
                  ),
                ],
              ),
            ),
          ),
          if (activeBudgets.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40.0, horizontal: 24.0),
                child: Center(
                  child: Column(
                    children: [
                      const Icon(LucideIcons.walletCards, size: 48, color: AppColors.textGrey),
                      const SizedBox(height: 16),
                      Text(
                        context.tr('no_active_budgets'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textGrey, fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        context.tr('no_active_budgets_sub'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textGrey, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 8.0),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final budget = activeBudgets[index];
                    final isOverdue = budget.isAutomatic &&
                        budget.nextRunDate != null &&
                        budget.nextRunDate!.isBefore(DateTime.now());
                    final hasError = budget.lastError != null && budget.lastError!.trim().isNotEmpty;
                    final schedColor = isOverdue ? warnFg : accentFg;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 16),
                      elevation: isDark ? 0 : 1,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF2D3940) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      color: isDark ? const Color(0xFF141B1E) : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        budget.title,
                                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: primaryText),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${context.tr('budget_cat_prefix', {'cat': budget.serviceType})} • ${budget.isAutomatic ? context.tr('automatic_recurring', {'freq': budget.frequency.replaceAll('_', ' ')}) : context.tr('manual_reservation')}',
                                        style: TextStyle(color: secondaryText, fontSize: 12.5, fontWeight: FontWeight.w500),
                                      ),
                                      if (budget.nextRunDate != null) ...[
                                        const SizedBox(height: 6),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(LucideIcons.calendarClock, size: 14, color: schedColor),
                                            const SizedBox(width: 5),
                                            Flexible(
                                              child: Text(
                                                isOverdue
                                                    ? context.tr('budget_due_now', {'date': _formatDateTime(budget.nextRunDate!)})
                                                    : context.tr('scheduled_prefix', {'date': _formatDateTime(budget.nextRunDate!)}),
                                                style: TextStyle(
                                                  color: schedColor,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  CurrencyFormatter.format(budget.amount),
                                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: accentFg),
                                ),
                              ],
                            ),
                            if (hasError) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                decoration: BoxDecoration(
                                  color: dangerFg.withValues(alpha: isDark ? 0.14 : 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: dangerFg.withValues(alpha: 0.35)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(LucideIcons.alertTriangle, size: 15, color: dangerFg),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        context.tr('budget_last_err', {'err': budget.lastError ?? ''}),
                                        style: TextStyle(fontSize: 11.5, color: dangerFg, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (budget.target != null && budget.target!.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF1B2428) : AppColors.background,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: isDark ? const Color(0xFF2D3940) : const Color(0xFFE2E8F0)),
                                ),
                                child: Text(
                                  '${context.tr('destination')}: ${(budget.providerName ?? '').toUpperCase()} (${budget.target})',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: primaryText),
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => _handleCancelBudget(context, walletProvider, budget),
                                    icon: const Icon(LucideIcons.lockOpen, size: 15),
                                    label: Text(context.tr('unlock_btn'), style: const TextStyle(fontWeight: FontWeight.w700)),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: dangerFg,
                                      side: BorderSide(color: dangerFg.withValues(alpha: 0.45), width: 1.2),
                                    ),
                                  ),
                                  ElevatedButton.icon(
                                    onPressed: () => _handleExecuteManual(context, walletProvider, budget),
                                    icon: const Icon(LucideIcons.checkSquare, size: 15),
                                    label: Text(context.tr('pay_subscription'), style: const TextStyle(fontWeight: FontWeight.w700)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryForest,
                                      foregroundColor: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  childCount: activeBudgets.length,
                ),
              ),
            ),
          if (completedBudgets.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24.0, 16.0, 24.0, 8.0),
                child: Text(
                  context.tr('budget_completed_cancelled'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textGrey),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final budget = completedBudgets[index];
                    final isCompleted = budget.status == 'completed';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(budget.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '${budget.serviceType} • ${isCompleted ? "Paid out" : "Unlocked"}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            CurrencyFormatter.format(budget.amount),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: isCompleted ? AppColors.successGreen : AppColors.textGrey,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: isCompleted
                                  ? AppColors.successGreen.withValues(alpha: 0.1)
                                  : AppColors.errorRed.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              budget.status.toUpperCase(),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: isCompleted ? AppColors.successGreen : AppColors.errorRed,
                              ),
                            ),
                          )
                        ],
                      ),
                    );
                  },
                  childCount: completedBudgets.length,
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ]
        ],
      ),
        ),
      ),
    );
  }
}

class CreateBudgetSheet extends StatefulWidget {
  final WalletProvider walletProvider;
  final bool startTour;

  const CreateBudgetSheet({
    super.key,
    required this.walletProvider,
    this.startTour = false,
  });

  @override
  State<CreateBudgetSheet> createState() => _CreateBudgetSheetState();
}

class _CreateBudgetSheetState extends State<CreateBudgetSheet> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final _targetController = TextEditingController();

  final GlobalKey _serviceKey = GlobalKey();
  final GlobalKey _autoSwitchKey = GlobalKey();
  final GlobalKey _scheduleKey = GlobalKey();
  final GlobalKey _targetKey = GlobalKey();
  final GlobalKey _providerPkgKey = GlobalKey();
  final GlobalKey _titleAmountKey = GlobalKey();
  final GlobalKey _submitKey = GlobalKey();
  Timer? _sheetTourTimer;
  bool _sheetTourActive = false;

  String _serviceType = 'Data';
  bool _isAutomatic = false;
  String _frequency = 'one_time';
  DateTime _scheduledDate = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _scheduledTime = const TimeOfDay(hour: 9, minute: 0);
  
  String _selectedProvider = '';
  Map<String, dynamic>? _selectedPackage;
  String _providerName = '';
  String _variationCode = '';

  // Data providers & packages
  final List<String> _dataProviders = ['MTN', 'Airtel', 'Glo', '9mobile', 'Smile', 'Spectranet'];
  final Map<String, List<Map<String, dynamic>>> _dataPackages = {
    'MTN': [
      {'name': 'MTN SME 500MB', 'amount': 150.0, 'code': '150.01'},
      {'name': 'MTN SME 1GB', 'amount': 290.0, 'code': '290.01'},
      {'name': 'MTN SME 2GB', 'amount': 580.0, 'code': '580.01'},
      {'name': 'MTN SME 5GB', 'amount': 1450.0, 'code': '1450.01'},
      {'name': 'MTN SME 10GB', 'amount': 2900.0, 'code': '2900.01'},
    ],
    'Airtel': [
      {'name': 'Airtel 1.5GB (30 Days)', 'amount': 1000.0, 'code': 'airtel-1000'},
      {'name': 'Airtel 3GB (30 Days)', 'amount': 1500.0, 'code': 'airtel-1500'},
      {'name': 'Airtel 10GB (30 Days)', 'amount': 3000.0, 'code': 'airtel-3000'},
    ],
    'Glo': [
      {'name': 'Glo 1.35GB (30 Days)', 'amount': 500.0, 'code': 'glo-500'},
      {'name': 'Glo 2.9GB (30 Days)', 'amount': 1000.0, 'code': 'glo-1000'},
      {'name': 'Glo 5.8GB (30 Days)', 'amount': 2000.0, 'code': 'glo-2000'},
    ],
    '9mobile': [
      {'name': '9mobile 1.5GB (30 Days)', 'amount': 1000.0, 'code': '9mobile-1000'},
      {'name': '9mobile 3GB (30 Days)', 'amount': 1500.0, 'code': '9mobile-1500'},
    ],
    'Smile': [
      {'name': 'Smile 1GB (30 Days)', 'amount': 1000.0, 'code': 'smile-1000'},
    ],
    'Spectranet': [
      {'name': 'Spectranet 5GB (30 Days)', 'amount': 2000.0, 'code': 'spectranet-5000'},
    ],
  };

  // Cable TV providers & packages
  final List<String> _cableProviders = ['DSTV', 'GOtv', 'StarTimes'];
  final Map<String, List<Map<String, dynamic>>> _cablePackages = {
    'DSTV': [
      {'name': 'DSTV Padi', 'amount': 2500.0, 'code': 'dstv-padi'},
      {'name': 'DSTV Yanga', 'amount': 3500.0, 'code': 'dstv-yanga'},
      {'name': 'DSTV Confam', 'amount': 6200.0, 'code': 'dstv-confam'},
      {'name': 'DSTV Compact', 'amount': 10500.0, 'code': 'dstv79'},
      {'name': 'DSTV Compact Plus', 'amount': 16600.0, 'code': 'dstv7'},
      {'name': 'DSTV Premium', 'amount': 24500.0, 'code': 'dstv3'},
    ],
    'GOtv': [
      {'name': 'GOtv Lite', 'amount': 1100.0, 'code': 'gotv-lite'},
      {'name': 'GOtv Jinja', 'amount': 2250.0, 'code': 'gotv-jinja'},
      {'name': 'GOtv Jolli', 'amount': 3300.0, 'code': 'gotv-jolli'},
      {'name': 'GOtv Max', 'amount': 4850.0, 'code': 'gotv-max'},
      {'name': 'GOtv Supa', 'amount': 6400.0, 'code': 'gotv-supa-plus'},
    ],
    'StarTimes': [
      {'name': 'StarTimes Nova', 'amount': 1200.0, 'code': 'nova'},
      {'name': 'StarTimes Basic', 'amount': 2600.0, 'code': 'basic'},
      {'name': 'StarTimes Smart', 'amount': 3500.0, 'code': 'smart'},
      {'name': 'StarTimes Classic', 'amount': 4500.0, 'code': 'classic'},
      {'name': 'StarTimes Super', 'amount': 4900.0, 'code': 'super'},
    ],
  };

  // Electricity providers
  final List<String> _electricityProviders = [
    'ikeja-electric',
    'eko-electric',
    'abuja-electric',
    'ibadan-electric',
    'kano-electric',
    'port-harcourt',
    'jos-electric',
    'kaduna-electric',
    'enugu-electric',
    'benin-electric'
  ];

  // Betting providers
  final List<String> _bettingProviders = [
    'betway',
    'bang-bet',
    'bet-way',
    'bet-land',
    'bet-king',
    '1x-bet',
    'naija-bet',
    'sporty-bet',
    'merry-bet'
  ];

  // WAEC packages
  final List<Map<String, dynamic>> _waecPackages = [
    {'name': 'WAEC Result Checker PIN', 'amount': 3200.0, 'code': 'waecdirect'},
    {'name': 'WAEC Registration PIN', 'amount': 18000.0, 'code': 'waec-registration'},
  ];

  // JAMB packages
  final List<Map<String, dynamic>> _jambPackages = [
    {'name': 'JAMB UTME PIN (No Mock)', 'amount': 4700.0, 'code': 'utme-no-mock'},
    {'name': 'JAMB UTME PIN (With Mock)', 'amount': 5700.0, 'code': 'utme-mock'},
    {'name': 'JAMB Direct Entry PIN', 'amount': 4700.0, 'code': 'de'},
  ];

  bool _isLoadingLiveVariations = false;
  List<Map<String, dynamic>>? _liveVariations;

  @override
  void initState() {
    super.initState();
    _targetController.addListener(_onTargetChanged);
    if (widget.startTour) {
      _sheetTourTimer = Timer(const Duration(milliseconds: 420), () {
        if (mounted) _showSheetTour(forceShow: false, startIndex: 0);
      });
    }
  }

  @override
  void dispose() {
    _sheetTourTimer?.cancel();
    if (CoachmarkModal.activeTipId == 'budgeting_sheet_tour') {
      CoachmarkModal.dismissActive(markSessionDismissed: false);
    }
    _targetController.removeListener(_onTargetChanged);
    _titleController.dispose();
    _amountController.dispose();
    _targetController.dispose();
    super.dispose();
  }

  void _showSheetTour({bool forceShow = false, int startIndex = 0}) {
    if (!mounted) return;
    _sheetTourActive = true;
    final steps = <CoachmarkStep>[
      CoachmarkStep(
        targetKey: _serviceKey,
        title: context.trRead('budget_step_service_title'),
        message: context.trRead('budget_step_service_body'),
        allowTargetTap: true,
        placement: CoachmarkPlacement.bottom,
      ),
      CoachmarkStep(
        targetKey: _autoSwitchKey,
        title: context.trRead('budget_step_auto_title'),
        message: context.trRead('budget_step_auto_body'),
        allowTargetTap: true,
        placement: CoachmarkPlacement.bottom,
      ),
      if (_isAutomatic)
        CoachmarkStep(
          targetKey: _scheduleKey,
          title: context.trRead('budget_step_schedule_title'),
          message: context.trRead('budget_step_schedule_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.bottom,
        ),
      if (_isAutomatic)
        CoachmarkStep(
          targetKey: _targetKey,
          title: context.trRead('budget_step_target_title'),
          message: context.trRead('budget_step_target_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.top,
        ),
      if (_isAutomatic)
        CoachmarkStep(
          targetKey: _providerPkgKey,
          title: context.trRead('budget_step_pkg_title'),
          message: context.trRead('budget_step_pkg_body'),
          allowTargetTap: true,
          placement: CoachmarkPlacement.top,
        ),
      CoachmarkStep(
        targetKey: _titleAmountKey,
        title: context.trRead('budget_step_amount_title'),
        message: context.trRead('budget_step_amount_body'),
        allowTargetTap: true,
        placement: CoachmarkPlacement.top,
      ),
      CoachmarkStep(
        targetKey: _submitKey,
        title: context.trRead('budget_step_submit_title'),
        message: context.trRead('budget_step_submit_body'),
        allowTargetTap: true,
        placement: CoachmarkPlacement.top,
      ),
    ];

    final clampedStart = startIndex.clamp(0, steps.length - 1);
    CoachmarkModal.showTour(
      context,
      tipId: 'budgeting_sheet_tour',
      forceShow: forceShow,
      startIndex: clampedStart,
      steps: steps,
    );
  }

  void _resumeSheetTourAt(int stepIndex) {
    if (!mounted || !_sheetTourActive) return;
    _sheetTourTimer?.cancel();
    _sheetTourTimer = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      final dismissed = await CoachmarkModal.isPermanentlyDismissed('budgeting_sheet_tour');
      if (!dismissed && mounted) {
        _showSheetTour(forceShow: true, startIndex: stepIndex);
      }
    });
  }

  /// Returns the correct dropdown popup background color for light/dark mode.
  Color get _ddColor {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? const Color(0xFF1B2420) : Colors.white;
  }

  /// Returns the correct text style for dropdown items in light/dark mode.
  TextStyle get _ddStyle {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextStyle(
      color: isDark ? const Color(0xFFF0F4F2) : const Color(0xFF1A1A1A),
      fontSize: 14,
      fontWeight: FontWeight.w500,
    );
  }

  void _onTargetChanged() {
    if (_serviceType != 'Data' && _serviceType != 'Airtime') return;
    final detectedCode = NetworkPrefixUtils.detectNetworkCode(_targetController.text.trim());
    if (detectedCode != null) {
      final detected = NetworkPrefixUtils.providerDisplayName(detectedCode);
      if (detected != _selectedProvider) {
        setState(() {
          _selectedProvider = detected;
          _providerName = detectedCode;
          if (_serviceType == 'Data') {
            _selectedPackage = null;
            _amountController.clear();
          }
        });
        if (_serviceType == 'Data') {
          _fetchLiveVariations();
        }
      }
    }
  }

  DateTime get _combinedScheduledDateTime => DateTime(
        _scheduledDate.year,
        _scheduledDate.month,
        _scheduledDate.day,
        _scheduledTime.hour,
        _scheduledTime.minute,
      );

  Future<void> _pickDate() async {
    final wasTour = CoachmarkModal.activeTipId == 'budgeting_sheet_tour';
    if (wasTour) CoachmarkModal.dismissActive(markSessionDismissed: false);
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _scheduledDate.isBefore(now) ? now : _scheduledDate,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) {
      setState(() => _scheduledDate = picked);
    }
    if (wasTour) _resumeSheetTourAt(2);
  }

  Future<void> _pickTime() async {
    final wasTour = CoachmarkModal.activeTipId == 'budgeting_sheet_tour';
    if (wasTour) CoachmarkModal.dismissActive(markSessionDismissed: false);
    final picked = await showTimePicker(
      context: context,
      initialTime: _scheduledTime,
    );
    if (picked != null && mounted) {
      setState(() => _scheduledTime = picked);
    }
    if (wasTour) _resumeSheetTourAt(3);
  }

  Future<void> _fetchLiveVariations() async {
    if (_selectedProvider.isEmpty) return;
    if (_serviceType != 'Data' && _serviceType != 'Cable TV') return;

    setState(() {
      _isLoadingLiveVariations = true;
      _liveVariations = null;
      _selectedPackage = null;
    });

    try {
      final variations = await VtPassService.fetchVariations(_selectedProvider, _serviceType);
      if (mounted) {
        setState(() {
          _isLoadingLiveVariations = false;
          if (variations != null && variations.isNotEmpty) {
            final mapped = variations.map<Map<String, dynamic>>((v) => {
              'name': v['name'],
              'amount': v['variation_amount'],
              'base_amount': v['base_amount'],
              'cashback_amount': v['cashback_amount'],
              'data_type': v['data_type'],
              'code': v['variation_code'],
            }).toList();
            _liveVariations = mapped;
            if (_serviceType == 'Data' && _selectedPackage == null) {
              final topHot = HotDealCurator.curate(mapped, serviceHint: 'Data', maxCount: 1).firstOrNull?.raw;
              if (topHot != null) {
                _selectedPackage = topHot;
                _variationCode = topHot['code'].toString();
                _amountController.text = topHot['amount'].toString();
                if (_titleController.text.trim().isEmpty) {
                  _titleController.text = '${topHot['name']} Budget';
                }
              }
            }
          }
        });
      }
    } catch (e) {
      debugPrint('Failed to fetch variations in sheet: $e');
      if (mounted) {
        setState(() {
          _isLoadingLiveVariations = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _getCurrentPackages() {
    if (_liveVariations != null && _liveVariations!.isNotEmpty) {
      return _liveVariations!;
    }
    if (_serviceType == 'Data') {
      return _dataPackages[_selectedProvider] ?? [];
    } else if (_serviceType == 'Cable TV') {
      return _cablePackages[_selectedProvider] ?? [];
    }
    return [];
  }

  void _onServiceTypeChanged(String val) {
    setState(() {
      _serviceType = val;
      _selectedProvider = '';
      _selectedPackage = null;
      _amountController.clear();
      _providerName = '';
      _variationCode = '';
      _liveVariations = null;

      if (_serviceType == 'WAEC') {
        _providerName = 'waec';
      } else if (_serviceType == 'JAMB') {
        _providerName = 'jamb';
      }
    });
    if (CoachmarkModal.activeTipId == 'budgeting_sheet_tour') {
      _resumeSheetTourAt(1);
    }
  }

  void _selectPackage(Map<String, dynamic> pkg) {
    setState(() {
      _selectedPackage = pkg;
      _variationCode = pkg['code'];
      // Prefill amount field to package cost, but let user increase it to lock more if they want!
      _amountController.text = pkg['amount'].toString();
      if (_titleController.text.trim().isEmpty) {
        _titleController.text = '${pkg['name']} Budget';
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid amount.')),
      );
      return;
    }

    if (amount > widget.walletProvider.availableBalance) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Insufficient available balance to fund this budget.')),
      );
      return;
    }

    final DateTime scheduledAt = _combinedScheduledDateTime;
    if (_isAutomatic && scheduledAt.isBefore(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please choose a future date and time for automatic execution.')),
      );
      return;
    }

    final double? subCost = _selectedPackage != null ? (_selectedPackage!['amount'] as double) : amount;

    final success = await widget.walletProvider.createBudget(
      title: _titleController.text.trim(),
      amount: amount,
      serviceType: _serviceType,
      providerName: _providerName.isNotEmpty ? _providerName : null,
      target: _targetController.text.isNotEmpty ? _targetController.text.trim() : null,
      variationCode: _variationCode.isNotEmpty ? _variationCode : null,
      isAutomatic: _isAutomatic,
      frequency: _frequency,
      subscriptionCost: subCost,
      scheduledAt: _isAutomatic ? scheduledAt : null,
    );

    if (success && mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Budget created and funds locked successfully!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final padding = MediaQuery.of(context).viewInsets;
    final packagesList = _getCurrentPackages();

    final maxSheetHeight = MediaQuery.of(context).size.height * 0.90;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + padding.bottom),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E201E) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('budget_sheet_title'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: context.tr('help_tour'),
                        onPressed: () => _showSheetTour(forceShow: true, startIndex: 0),
                        icon: const Icon(LucideIcons.helpCircle, size: 20),
                      ),
                      IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(LucideIcons.x)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Column(
                    key: _serviceKey,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('budget_svc_type'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: _serviceType,
                        dropdownColor: _ddColor,
                        style: _ddStyle,
                        decoration: const InputDecoration(
                          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                        items: const ['Airtime', 'Data', 'Cable TV', 'Electricity', 'Betting', 'WAEC', 'JAMB'].map((e) {
                          final color = _budgetServiceColor(e);
                          return DropdownMenuItem<String>(
                            value: e,
                            child: Row(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(_budgetServiceIcon(e), size: 15, color: color),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _budgetServiceLabel(context, e),
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            _onServiceTypeChanged(val);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  KeyedSubtree(
                    key: _autoSwitchKey,
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(context.tr('budget_auto_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      subtitle: Text(context.tr('budget_auto_sub')),
                      value: _isAutomatic,
                      onChanged: (val) {
                        final wasTour = CoachmarkModal.activeTipId == 'budgeting_sheet_tour';
                        setState(() {
                          _isAutomatic = val;
                        });
                        if (wasTour && val) {
                          // Wait for schedule fields to build, then spotlight Frequency / Date & Time
                          _resumeSheetTourAt(2);
                        }
                      },
                    ),
                  ),
                  if (_isAutomatic) ...[
                    const SizedBox(height: 12),
                    Column(
                      key: _scheduleKey,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr('budget_freq_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: _frequency,
                          dropdownColor: _ddColor,
                          style: _ddStyle,
                          decoration: const InputDecoration(
                            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'one_time',
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.calendarCheck, size: 15, color: Color(0xFF10B981)),
                                  const SizedBox(width: 8),
                                  Flexible(child: Text(context.tr('bulk_freq_once'), overflow: TextOverflow.ellipsis)),
                                ],
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'daily',
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.sun, size: 15, color: Color(0xFFF59E0B)),
                                  const SizedBox(width: 8),
                                  Flexible(child: Text(context.tr('daily').toUpperCase(), overflow: TextOverflow.ellipsis)),
                                ],
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'weekly',
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.calendarDays, size: 15, color: Color(0xFF3B82F6)),
                                  const SizedBox(width: 8),
                                  Flexible(child: Text(context.tr('weekly').toUpperCase(), overflow: TextOverflow.ellipsis)),
                                ],
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'monthly',
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.calendarRange, size: 15, color: Color(0xFF8B5CF6)),
                                  const SizedBox(width: 8),
                                  Flexible(child: Text(context.tr('monthly').toUpperCase(), overflow: TextOverflow.ellipsis)),
                                ],
                              ),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _frequency = val;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 14),
                        Text(context.tr('budget_sched_dt'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pickDate,
                                icon: const Icon(LucideIcons.calendar, size: 15),
                                label: Text(
                                  '${_scheduledDate.day.toString().padLeft(2, '0')}/${_scheduledDate.month.toString().padLeft(2, '0')}/${_scheduledDate.year}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pickTime,
                                icon: const Icon(LucideIcons.clock, size: 15),
                                label: Text(
                                  _scheduledTime.format(context),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          context.tr('budget_locks_for', {'date': _formatDateTime(_combinedScheduledDateTime)}),
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Column(
                      key: _targetKey,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr('budget_dest_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _targetController,
                          keyboardType: (_serviceType == 'Data' || _serviceType == 'Airtime')
                              ? TextInputType.phone
                              : TextInputType.text,
                          decoration: InputDecoration(
                            hintText: (_serviceType == 'Data' || _serviceType == 'Airtime')
                                ? context.tr('budget_dest_hint_phone')
                                : context.tr('budget_dest_hint_id'),
                            prefixIcon: Icon(
                              (_serviceType == 'Data' || _serviceType == 'Airtime')
                                  ? LucideIcons.phone
                                  : LucideIcons.hash,
                            ),
                          ),
                          validator: (value) => value == null || value.trim().isEmpty ? 'Destination Target is required' : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],

              // Keyed wrapper covering whichever dynamic provider & package fields appear
              Column(
                key: _providerPkgKey,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              // Dynamic fields based on service type selection
              if (_isAutomatic && _serviceType == 'Airtime') ...[
                Text(context.tr('select_network'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _selectedProvider.isEmpty ? null : _selectedProvider,
                  hint: Text(context.tr('select_network'), overflow: TextOverflow.ellipsis),
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.signal)),
                  items: _dataProviders.map((e) {
                    return DropdownMenuItem<String>(
                      value: e,
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: _carrierDotColor(e),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Text(e, overflow: TextOverflow.ellipsis, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedProvider = val;
                        _providerName = val.toLowerCase();
                        if (_titleController.text.trim().isEmpty) {
                          _titleController.text = '$val Airtime Budget';
                        }
                      });
                    }
                  },
                  validator: (value) => value == null ? context.trRead('select_network') : null,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [100, 200, 500, 1000, 2000].map((amt) {
                    final selected = _amountController.text.trim() == '$amt';
                    return ChoiceChip(
                      showCheckmark: false,
                      label: Text('₦$amt'),
                      selected: selected,
                      selectedColor: AppColors.primaryForest,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : null,
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) {
                        setState(() {
                          _amountController.text = '$amt';
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
              ],

              if (_isAutomatic && _serviceType == 'Data') ...[
                Text(context.tr('select_network'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _selectedProvider.isEmpty ? null : _selectedProvider,
                  hint: Text(context.tr('select_network'), overflow: TextOverflow.ellipsis),
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.wifi)),
                  items: _dataProviders.map((e) {
                    return DropdownMenuItem<String>(value: e, child: Text(e, overflow: TextOverflow.ellipsis, maxLines: 1));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedProvider = val;
                        _providerName = val.toLowerCase();
                        _selectedPackage = null;
                        _amountController.clear();
                      });
                      _fetchLiveVariations();
                    }
                  },
                  validator: (value) => value == null ? 'Network provider is required' : null,
                ),
                const SizedBox(height: 16),
                if (_selectedProvider.isNotEmpty) ...[
                  HotDealsInlineSection(
                    packages: packagesList,
                    selectedPackage: _selectedPackage,
                    isLoading: _isLoadingLiveVariations,
                    isLiveCatalog: packagesList.length > 6,
                    serviceHint: 'Data',
                    onSelectPackage: _selectPackage,
                    onBrowseAll: () async {
                      if (packagesList.isEmpty) return;
                      final wasTour = CoachmarkModal.activeTipId == 'budgeting_sheet_tour';
                      if (wasTour) CoachmarkModal.dismissActive(markSessionDismissed: false);
                      final picked = await PackagePickerSheet.show(
                        context,
                        title: 'Choose $_selectedProvider Data Plan',
                        packages: packagesList,
                        selectedCode: _selectedPackage?['code']?.toString(),
                      );
                      if (picked != null && mounted) {
                        _selectPackage(picked);
                      }
                      if (wasTour && mounted) {
                        _resumeSheetTourAt(picked != null ? 5 : 4);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                ],
              ],

              if (_isAutomatic && _serviceType == 'Cable TV') ...[
                Text(context.tr('cable_biller_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _selectedProvider.isEmpty ? null : _selectedProvider,
                  hint: Text(context.tr('select_tv_hint'), overflow: TextOverflow.ellipsis),
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.tv)),
                  items: _cableProviders.map((e) {
                    return DropdownMenuItem<String>(value: e, child: Text(e, overflow: TextOverflow.ellipsis, maxLines: 1));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedProvider = val;
                        _providerName = val.toLowerCase();
                        _selectedPackage = null;
                        _amountController.clear();
                      });
                      _fetchLiveVariations();
                    }
                  },
                  validator: (value) => value == null ? 'Biller provider is required' : null,
                ),
                const SizedBox(height: 16),
                if (_selectedProvider.isNotEmpty) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(context.tr('cable_package_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      if (_isLoadingLiveVariations)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryForest),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildPackagePickerField(
                    title: 'Choose $_selectedProvider Bouquet',
                    hint: _isLoadingLiveVariations ? context.tr('loading_live_plans') : context.tr('tap_search_bouquet'),
                    icon: LucideIcons.tv,
                    packages: packagesList,
                  ),
                  const SizedBox(height: 16),
                ],
              ],

              if (_isAutomatic && _serviceType == 'Electricity') ...[
                Text(context.tr('electricity_biller_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _selectedProvider.isEmpty ? null : _selectedProvider,
                  hint: Text(context.tr('select_disco_hint'), overflow: TextOverflow.ellipsis),
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.zap)),
                  items: _electricityProviders.map((e) {
                    return DropdownMenuItem<String>(
                      value: e,
                      child: Text(e.replaceAll("-", " ").toUpperCase(), overflow: TextOverflow.ellipsis, maxLines: 1),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedProvider = val;
                        _providerName = val;
                        if (_titleController.text.trim().isEmpty) {
                          _titleController.text = '${val.replaceAll("-", " ").toUpperCase()} Budget';
                        }
                      });
                    }
                  },
                  validator: (value) => value == null ? 'Electricity Biller is required' : null,
                ),
                const SizedBox(height: 16),
                const Text('Meter Type', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _variationCode.isEmpty ? 'prepaid' : _variationCode,
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.activity)),
                  items: const [
                    DropdownMenuItem(value: 'prepaid', child: Text('Prepaid')),
                    DropdownMenuItem(value: 'postpaid', child: Text('Postpaid')),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _variationCode = val;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
              ],

              if (_isAutomatic && _serviceType == 'Betting') ...[
                Text(context.tr('betting_company_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _selectedProvider.isEmpty ? null : _selectedProvider,
                  hint: Text(context.tr('select_betting_hint'), overflow: TextOverflow.ellipsis),
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.gamepad2)),
                  items: _bettingProviders.map((e) {
                    return DropdownMenuItem<String>(value: e, child: Text(e.toUpperCase(), overflow: TextOverflow.ellipsis, maxLines: 1));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedProvider = val;
                        _providerName = val;
                        if (_titleController.text.trim().isEmpty) {
                          _titleController.text = '${val.toUpperCase()} Wallet Budget';
                        }
                      });
                    }
                  },
                  validator: (value) => value == null ? 'Betting company is required' : null,
                ),
                const SizedBox(height: 16),
              ],

              if (_isAutomatic && _serviceType == 'WAEC') ...[
                Text(context.tr('exam_package_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<Map<String, dynamic>>(
                  isExpanded: true,
                  value: _selectedPackage,
                  hint: Text(context.tr('select_exam_hint'), overflow: TextOverflow.ellipsis),
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.graduationCap)),
                  items: _waecPackages.map((pkg) {
                    return DropdownMenuItem<Map<String, dynamic>>(
                      value: pkg,
                      child: Text(
                        '${pkg['name']} (${CurrencyFormatter.format(pkg['amount'])})',
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      _selectPackage(val);
                    }
                  },
                  validator: (value) => value == null ? 'Package is required' : null,
                ),
                const SizedBox(height: 16),
              ],

              if (_isAutomatic && _serviceType == 'JAMB') ...[
                Text(context.tr('exam_package_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                DropdownButtonFormField<Map<String, dynamic>>(
                  isExpanded: true,
                  value: _selectedPackage,
                  hint: Text(context.tr('select_exam_hint'), overflow: TextOverflow.ellipsis),
                  dropdownColor: _ddColor,
                  style: _ddStyle,
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.award)),
                  items: _jambPackages.map((pkg) {
                    return DropdownMenuItem<Map<String, dynamic>>(
                      value: pkg,
                      child: Text(
                        '${pkg['name']} (${CurrencyFormatter.format(pkg['amount'])})',
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      _selectPackage(val);
                    }
                  },
                  validator: (value) => value == null ? 'Package is required' : null,
                ),
                const SizedBox(height: 16),
              ],
                ],
              ),

              Column(
                key: _titleAmountKey,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('budget_title_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _titleController,
                    decoration: InputDecoration(
                      hintText: context.tr('budget_title_hint'),
                      prefixIcon: const Icon(LucideIcons.fileText),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty ? context.trRead('title_required') : null,
                  ),
                  const SizedBox(height: 16),

                  Text(context.tr('budget_locked_sum'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _amountController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      hintText: context.tr('budget_amount_hint'),
                      prefixIcon: const Icon(LucideIcons.coins),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) return context.trRead('amount_required');
                      final val = double.tryParse(value.trim()) ?? 0.0;
                      if (val <= 0.0) return context.trRead('invalid_amount');
                      if (_serviceType == 'Electricity' && val < 1000.0) {
                        return context.trRead('electricity_min_error');
                      }
                      if (_selectedPackage != null) {
                        final pkgAmount = _selectedPackage!['amount'] as double;
                        if (val < pkgAmount) {
                          return context.trRead('must_lock_pkg_price', {'amt': CurrencyFormatter.format(pkgAmount)});
                        }
                      }
                      return null;
                    },
                  ),
                ],
              ),
              if (_selectedPackage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.accentLime.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.info,
                        size: 16,
                        color: isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr('budget_per_run_note', {
                            'amt': CurrencyFormatter.format(_selectedPackage!['amount']),
                          }),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDark ? const Color(0xFFD1FAE5) : AppColors.primaryForest,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const SizedBox(height: 32),
              SizedBox(
                key: _submitKey,
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(context.tr('budget_create_btn'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
        ),
      ),
    );
  }

  Widget _buildPackagePickerField({
    required String title,
    required String hint,
    required IconData icon,
    required List<Map<String, dynamic>> packages,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasSelection = _selectedPackage != null;
    final cashback = (_selectedPackage?['cashback_amount'] as num?)?.toDouble() ?? 0.0;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        if (packages.isEmpty) return;
        final wasTour = CoachmarkModal.activeTipId == 'budgeting_sheet_tour';
        if (wasTour) CoachmarkModal.dismissActive(markSessionDismissed: false);
        final picked = await PackagePickerSheet.show(
          context,
          title: title,
          packages: packages,
          selectedCode: _selectedPackage?['code']?.toString(),
        );
        if (picked != null && mounted) {
          _selectPackage(picked);
        }
        if (wasTour && mounted) {
          _resumeSheetTourAt(picked != null ? 5 : 4);
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          prefixIcon: Icon(icon),
          suffixIcon: const Icon(LucideIcons.search, size: 18),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                hasSelection
                    ? '${_selectedPackage!['name']} (${CurrencyFormatter.format(_selectedPackage!['amount'])})'
                    : hint,
                style: TextStyle(
                  fontSize: 13.5,
                  color: hasSelection ? (isDark ? Colors.white : AppColors.textDark) : AppColors.textGrey,
                  fontWeight: hasSelection ? FontWeight.w600 : FontWeight.normal,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
            if (cashback > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.successGreen.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '+₦${cashback.toStringAsFixed(0)}',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.successGreen),
                ),
              ),
            ],
          ],
        ),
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

IconData _budgetServiceIcon(String serviceType) {
  switch (serviceType) {
    case 'Airtime':
      return LucideIcons.phone;
    case 'Data':
      return LucideIcons.wifi;
    case 'Cable TV':
      return LucideIcons.tv;
    case 'Electricity':
      return LucideIcons.zap;
    case 'Betting':
      return LucideIcons.gamepad2;
    case 'WAEC':
      return LucideIcons.graduationCap;
    case 'JAMB':
      return LucideIcons.award;
    default:
      return LucideIcons.wallet;
  }
}

Color _budgetServiceColor(String serviceType) {
  switch (serviceType) {
    case 'Airtime':
      return const Color(0xFF10B981);
    case 'Data':
      return const Color(0xFF0EA5E9);
    case 'Cable TV':
      return const Color(0xFFF43F5E);
    case 'Electricity':
      return const Color(0xFFF59E0B);
    case 'Betting':
      return const Color(0xFF8B5CF6);
    case 'WAEC':
      return const Color(0xFF6366F1);
    case 'JAMB':
      return const Color(0xFFEA580C);
    default:
      return AppColors.primaryForest;
  }
}

String _budgetServiceLabel(BuildContext context, String serviceType) {
  switch (serviceType) {
    case 'Airtime':
      return context.tr('svc_airtime');
    case 'Data':
      return context.tr('svc_data');
    case 'Cable TV':
      return context.tr('svc_cable');
    case 'Electricity':
      return context.tr('svc_electricity');
    case 'Betting':
      return context.tr('svc_betting');
    default:
      return serviceType;
  }
}

Color _carrierDotColor(String provider) {
  switch (provider.toLowerCase()) {
    case 'mtn':
      return const Color(0xFFEAB308);
    case 'airtel':
      return const Color(0xFFEF4444);
    case 'glo':
      return const Color(0xFF22C55E);
    case '9mobile':
      return const Color(0xFF0F766E);
    default:
      return AppColors.primaryForest;
  }
}
