import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/theme/theme_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/company/data/models/organization_model.dart';
import 'package:mspay/features/company/presentation/pages/company_auth_screen.dart';
import 'package:mspay/features/company/presentation/pages/tabs/company_beneficiaries_tab.dart';
import 'package:mspay/features/company/presentation/pages/tabs/company_dashboard_tab.dart';
import 'package:mspay/features/company/presentation/pages/tabs/company_expenditures_tab.dart';
import 'package:mspay/features/company/presentation/pages/tabs/company_profile_tab.dart';
import 'package:mspay/features/company/presentation/pages/tabs/company_schedules_tab.dart';
import 'package:mspay/features/company/presentation/state/company_provider.dart';
import 'package:mspay/features/dashboard/presentation/pages/main_navigation_holder.dart';
import 'package:mspay/features/utilities/presentation/pages/bulk_subscription_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/cable_tv_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/electricity_screen.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/presentation/pages/budget_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/fund_wallet_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/transaction_receipt_screen.dart';

class CompanyConsoleScreen extends StatefulWidget {
  final bool isRootHome;
  const CompanyConsoleScreen({super.key, this.isRootHome = false});

  @override
  State<CompanyConsoleScreen> createState() => _CompanyConsoleScreenState();
}

class _CompanyConsoleScreenState extends State<CompanyConsoleScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<CompanyBeneficiariesTabState> _benKey = GlobalKey<CompanyBeneficiariesTabState>();

  int _selectedIndex = 0;
  bool _isLoading = false;

  double _walletBalance = 0.0;
  double _lockedBudgetAmount = 0.0;
  List<Map<String, dynamic>> _transactions = [];
  List<Map<String, dynamic>> _lists = [];
  List<Map<String, dynamic>> _scheduledSubs = [];

  static const _navItems = [
    (label: 'Dashboard', icon: LucideIcons.layoutDashboard),
    (label: 'Beneficiaries', icon: LucideIcons.users),
    (label: 'Bulk & Scheduled', icon: LucideIcons.calendarClock),
    (label: 'Expenditures', icon: LucideIcons.receipt),
    (label: 'Company Profile', icon: LucideIcons.building2),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  Future<void> _loadAll() async {
    final uid = SupabaseService.client.auth.currentUser?.id;
    if (uid == null) return;
    final company = context.read<CompanyProvider>();
    final org = await company.ensureLoaded();
    if (!mounted || org == null) return;

    setState(() => _isLoading = true);
    try {
      final profileFut = SupabaseService.client
          .from('profiles')
          .select('wallet_balance')
          .eq('id', uid)
          .maybeSingle();
      final budgetsFut = SupabaseService.client
          .from('budgets')
          .select('amount, status')
          .eq('profile_id', uid)
          .eq('status', 'active');
      final txsFut = SupabaseService.client
          .from('transactions')
          .select()
          .eq('profile_id', uid)
          .order('created_at', ascending: false)
          .limit(250);
      final listsFut = SupabaseService.client
          .from('bulk_receiver_lists')
          .select('*, bulk_receivers(*)')
          .eq('profile_id', uid)
          .order('created_at', ascending: false);
      final schedsFut = SupabaseService.client
          .from('scheduled_bulk_subscriptions')
          .select()
          .eq('profile_id', uid)
          .order('created_at', ascending: false);

      final profileMap = await profileFut;
      final lockedBudgets = await budgetsFut;
      final txs = await txsFut;
      final rawLists = await listsFut;
      final scheds = await schedsFut;

      final lockedSum = lockedBudgets.fold<double>(
        0.0,
        (sum, b) => sum + (((b as Map)['amount'] as num?)?.toDouble() ?? 0.0),
      );

      final parsedLists = rawLists.map((l) {
        final m = Map<String, dynamic>.from(l as Map);
        m['receivers'] = List<Map<String, dynamic>>.from(
          ((m['bulk_receivers'] as List<dynamic>?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
        );
        return m;
      }).toList();

      if (mounted) {
        setState(() {
          _walletBalance = (profileMap?['wallet_balance'] as num?)?.toDouble() ?? 0.0;
          _lockedBudgetAmount = lockedSum;
          _transactions = txs.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _lists = parsedLists;
          _scheduledSubs = scheds.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        });
      }
    } catch (e) {
      debugPrint('Company console load error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openBulkSub({String? serviceType, String? listId, bool scheduleMode = false}) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => BulkSubscriptionScreen(
              autoStartTour: false,
              initialServiceType: serviceType,
              initialListId: listId,
              initialScheduleEnabled: scheduleMode,
            ),
          ),
        )
        .then((_) => _loadAll());
  }

  void _openReceipt(Map<String, dynamic> tx) {
    final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
    final catRaw = (tx['category'] ?? 'bills').toString().toLowerCase();
    final cat = TransactionCategory.values.firstWhere(
      (c) => c.name == catRaw,
      orElse: () => TransactionCategory.bills,
    );
    final stRaw = (tx['status'] ?? 'pending').toString().toLowerCase();
    final status = TransactionStatus.values.firstWhere(
      (s) => s.name == stRaw,
      orElse: () => TransactionStatus.pending,
    );
    final model = TransactionModel(
      id: tx['id'].toString(),
      title: tx['title']?.toString() ?? 'Transaction',
      subtitle: tx['subtitle']?.toString() ?? '',
      amount: amt,
      date: DateTime.tryParse(tx['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
      category: cat,
      status: status,
      reference: tx['reference']?.toString() ?? '',
      provider: (tx['provider']?.toString().isNotEmpty == true)
          ? tx['provider'].toString()
          : 'PayLenze',
      vendorReference: tx['vendor_reference']?.toString(),
    );
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TransactionReceiptScreen(transaction: model)),
    );
  }

  void _switchToPersonalApp() {
    context.read<CompanyProvider>().setPreferPersonalApp(true);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainNavigationHolder()),
    );
  }

  Future<void> _signOut() async {
    BrandedLoadingOverlay.show(context, message: 'Signing out...');
    try {
      context.read<CompanyProvider>().reset();
      await context.read<AuthProvider>().signOut();
    } finally {
      BrandedLoadingOverlay.dismiss();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final company = context.watch<CompanyProvider>();
    final org = company.organization;

    if (company.isLoading && org == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (org == null) {
      return const CompanyAuthScreen(initialTab: 1, registerOnlyForCurrentUser: true);
    }

    final totalBeneficiaries = _lists.fold<int>(
      0,
      (sum, l) => sum + ((l['receivers'] as List<dynamic>? ?? []).length),
    );

    final bg = isDark ? const Color(0xFF0E1116) : const Color(0xFFF3F6F4);
    final headerBg = isDark ? const Color(0xFF141820) : Colors.white;
    final border = isDark ? const Color(0xFF232833) : Colors.grey.shade200;
    final titleColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;

    final bodyContent = IndexedStack(
      index: _selectedIndex,
      children: [
        CompanyDashboardTab(
          org: org,
          walletBalance: _walletBalance,
          lockedBudgetAmount: _lockedBudgetAmount,
          transactions: _transactions,
          lists: _lists,
          totalBeneficiaries: totalBeneficiaries,
          scheduledSubs: _scheduledSubs,
          isDark: isDark,
          onFundWallet: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const FundWalletScreen()))
              .then((_) => _loadAll()),
          onOpenBulkSub: () => _openBulkSub(),
          onOpenBeneficiaries: () => setState(() => _selectedIndex = 1),
          onCreateBeneficiaryList: () {
            setState(() => _selectedIndex = 1);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _benKey.currentState?.openCreateListDialog(),
            );
          },
          onOpenElectricity: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const ElectricityScreen()))
              .then((_) => _loadAll()),
          onOpenCable: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const CableTvScreen()))
              .then((_) => _loadAll()),
          onOpenBudgets: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const BudgetScreen()))
              .then((_) => _loadAll()),
          onOpenExpenditures: () => setState(() => _selectedIndex = 3),
          onTapTransaction: _openReceipt,
        ),
        CompanyBeneficiariesTab(
          key: _benKey,
          org: org,
          lists: _lists,
          isLoading: _isLoading,
          isDark: isDark,
          onRefresh: _loadAll,
          onUseListInBulk: (service, listId, {bool scheduleMode = false}) =>
              _openBulkSub(serviceType: service, listId: listId, scheduleMode: scheduleMode),
        ),
        CompanySchedulesTab(
          scheduledSubs: _scheduledSubs,
          lists: _lists,
          isDark: isDark,
          onRefresh: _loadAll,
          onNewBulkSub: () => _openBulkSub(scheduleMode: false),
          onNewScheduledSub: () => _openBulkSub(scheduleMode: true),
        ),
        CompanyExpendituresTab(
          transactions: _transactions,
          isDark: isDark,
          onTapTransaction: _openReceipt,
        ),
        CompanyProfileTab(org: org, isDark: isDark),
      ],
    );

    return LayoutBuilder(
      builder: (_, constraints) {
        final isDesktop = constraints.maxWidth >= 960;
        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: bg,
          drawer: isDesktop ? null : Drawer(child: _buildSidebar(org, isDrawer: true)),
          body: Row(
            children: [
              if (isDesktop) SizedBox(width: 248, child: _buildSidebar(org, isDrawer: false)),
              Expanded(
                child: Column(
                  children: [
                    // Top App Bar
                    Container(
                      height: 62,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: headerBg,
                        border: Border(bottom: BorderSide(color: border)),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Row(
                          children: [
                            if (!isDesktop)
                              IconButton(
                                icon: Icon(LucideIcons.menu, color: titleColor),
                                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                              ),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      _navItems[_selectedIndex].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: titleColor),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryForest.withValues(alpha: isDark ? 0.35 : 0.1),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      'BUSINESS',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (constraints.maxWidth >= 540)
                              Container(
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryForest.withValues(alpha: isDark ? 0.28 : 0.08),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  CurrencyFormatter.format(_walletBalance),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                                  ),
                                ),
                              ),
                            IconButton(
                              tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                              icon: Icon(isDark ? LucideIcons.sun : LucideIcons.moon, size: 19, color: titleColor),
                              onPressed: () => context.read<ThemeProvider>().toggleTheme(!isDark),
                            ),
                            IconButton(
                              tooltip: 'Refresh Data',
                              icon: Icon(LucideIcons.refreshCw, size: 18, color: titleColor),
                              onPressed: _loadAll,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_isLoading) const LinearProgressIndicator(minHeight: 2, color: AppColors.primaryForest),
                    Expanded(child: bodyContent),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSidebar(OrganizationModel org, {required bool isDrawer}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF003522), AppColors.primaryForest, Color(0xFF02281B)],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // Brand header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.accentLime,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(LucideIcons.building2, color: Color(0xFF003522), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('PAYLENZE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5, letterSpacing: 1.0)),
                        Text(
                          org.companyName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.accentLime, fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            const SizedBox(height: 10),

            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _navItems.length,
                itemBuilder: (_, i) {
                  final item = _navItems[i];
                  final selected = _selectedIndex == i;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: selected ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () {
                          setState(() => _selectedIndex = i);
                          if (isDrawer) Navigator.pop(context);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          child: Row(
                            children: [
                              Icon(item.icon, size: 18, color: selected ? AppColors.primaryForest : Colors.white70),
                              const SizedBox(width: 12),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                  color: selected ? AppColors.primaryForest : Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            const Divider(color: Colors.white12, height: 1),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    leading: const Icon(LucideIcons.smartphone, color: Colors.white70, size: 18),
                    title: const Text('Personal App View', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                    onTap: () {
                      if (isDrawer) Navigator.pop(context);
                      _switchToPersonalApp();
                    },
                  ),
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    leading: const Icon(LucideIcons.logOut, color: Colors.white70, size: 18),
                    title: const Text('Log Out', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                    onTap: () {
                      if (isDrawer) Navigator.pop(context);
                      _signOut();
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
}
