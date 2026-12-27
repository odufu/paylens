import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/coachmark_modal.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/profile/presentation/pages/admin_console_screen.dart';
import 'package:mspay/features/profile/presentation/pages/support_console_screen.dart';
import 'package:mspay/features/dashboard/presentation/pages/dashboard_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/fund_wallet_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/budget_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/transaction_history_screen.dart';
import 'package:mspay/features/chatbot/presentation/pages/chatbot_screen.dart';
import 'package:mspay/features/profile/presentation/pages/profile_screen.dart';
import 'package:mspay/features/chatbot/presentation/state/chat_provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/wallet/presentation/widgets/bonus_unlock_celebration_modal.dart';
import 'package:mspay/features/wallet/presentation/widgets/bonus_guide_sheet.dart';
import 'package:mspay/features/wallet/data/models/bonus_unlock_rule_model.dart';
import 'package:mspay/core/utils/currency_formatter.dart';

class MainNavigationHolder extends StatefulWidget {
  const MainNavigationHolder({super.key});

  @override
  State<MainNavigationHolder> createState() => MainNavigationHolderState();
}

class MainNavigationHolderState extends State<MainNavigationHolder> {
  int _currentIndex = 0;
  int _budgetTourRequestId = 0;
  bool _isSideNavCollapsed = false;
  WalletProvider? _walletProviderRef;
  Timer? _bonusCelebrationTimer;
  Timer? _scheduledCelebrationTimer;
  Timer? _bonusHintBannerTimer;
  bool _shownBonusHintBanner = false;
  final Set<String> _scheduledBonusRuleIds = {};
  bool _isShowingCelebration = false;
  final math.Random _rng = math.Random();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _walletProviderRef = context.read<WalletProvider>();
      _walletProviderRef?.addListener(_onWalletChanged);
      _onWalletChanged();
      // Quiet, non-blocking referral & bonus hint banner once per session (after initial welcome settles)
      _bonusHintBannerTimer = Timer(const Duration(seconds: 7), () {
        if (!mounted || _shownBonusHintBanner || _isShowingCelebration) return;
        final wp = _walletProviderRef;
        if (wp == null) return;
        _shownBonusHintBanner = true;
        final firstName = BonusUnlockRuleModel.firstNameFrom(
          context.read<AuthProvider>().userFullName,
        );
        BonusGuideSheet.showQuietBanner(context, wp, customerName: firstName);
      });
    });
  }

  @override
  void dispose() {
    _bonusCelebrationTimer?.cancel();
    _scheduledCelebrationTimer?.cancel();
    _bonusHintBannerTimer?.cancel();
    _walletProviderRef?.removeListener(_onWalletChanged);
    super.dispose();
  }

  void _onWalletChanged() {
    if (!mounted) return;
    final wp = _walletProviderRef;
    if (wp == null) return;

    // 1. Bonus unlock celebration — random delay 2.5s to 7.5s (< 10s) so it never collides with receipt modal
    final pendingBonus = wp.uncelebratedBonusRules
        .where((r) => !_scheduledBonusRuleIds.contains(r.id))
        .toList();
    if (pendingBonus.isNotEmpty) {
      final ids = pendingBonus.map((r) => r.id).toList();
      _scheduledBonusRuleIds.addAll(ids);
      final delayMs = 2500 + _rng.nextInt(5001); // 2.5s – 7.5s
      _bonusCelebrationTimer?.cancel();
      _bonusCelebrationTimer = Timer(Duration(milliseconds: delayMs), () async {
        if (!mounted) return;
        final overlay = Overlay.maybeOf(context, rootOverlay: true);
        if (overlay == null) return;
        _isShowingCelebration = true;
        final firstName = BonusUnlockRuleModel.firstNameFrom(
          context.read<AuthProvider>().userFullName,
        );
        await BonusUnlockCelebrationModal.showOverlay(
          overlay,
          completedRules: pendingBonus,
          customerName: firstName,
        );
        await wp.markBonusRulesCelebrated(ids);
        _isShowingCelebration = false;
      });
    }

    // 2. Scheduled bill execution success celebration — random delay 1.5s to 4.5s
    final scheduledTxns = wp.consumeScheduledBillCelebrations();
    if (scheduledTxns.isNotEmpty && !_isShowingCelebration) {
      final tx = scheduledTxns.first;
      final delayMs = 1500 + _rng.nextInt(3001); // 1.5s – 4.5s
      _scheduledCelebrationTimer?.cancel();
      _scheduledCelebrationTimer = Timer(Duration(milliseconds: delayMs), () async {
        if (!mounted) return;
        final overlay = Overlay.maybeOf(context, rootOverlay: true);
        if (overlay == null) return;
        _isShowingCelebration = true;
        final firstName = BonusUnlockRuleModel.firstNameFrom(
          context.read<AuthProvider>().userFullName,
        );
        await BonusUnlockCelebrationModal.showOverlay(
          overlay,
          customerName: firstName,
          customHeading: context.trRead('sched_celeb_heading', {'name': firstName}),
          customSubtitle: context.trRead('sched_celeb_sub'),
          customAmountLabel: CurrencyFormatter.format(tx.amount.abs()),
          customFooterLabel: tx.title,
        );
        _isShowingCelebration = false;
      });
    }
  }

  void onTabSelected(int index) {
    if (_currentIndex == 1 && index != 1) {
      CoachmarkModal.dismissActive(markSessionDismissed: false);
    }
    setState(() {
      _currentIndex = index;
      if (index == 1) {
        _budgetTourRequestId++;
      }
    });
  }

  List<Widget> _buildPages() => [
        const DashboardScreen(),
        BudgetScreen(
          isActive: _currentIndex == 1,
          autoStartTour: true,
          tourRequestId: _budgetTourRequestId,
        ),
        const FundWalletScreen(),
        const TransactionHistoryScreen(),
        const ProfileScreen(),
      ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textTheme = Theme.of(context).textTheme;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;
    final authProvider = Provider.of<AuthProvider>(context);
    final chatProvider = Provider.of<ChatProvider>(context);

    if (isDesktop) {
      return Scaffold(
        body: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0C1013) : const Color(0xFFF8F9FA),
          ),
          child: Row(
            children: [
              // Collapsable Desktop Side Nav
              _buildDesktopSideNav(context, isDark, textTheme, authProvider),
              // Vertical Divider line
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.grey.shade200,
              ),
              // Active Sub-page Content
              Expanded(
                child: IndexedStack(
                  index: _currentIndex,
                  children: _buildPages(),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Mobile Viewport (Original layout)
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _buildPages(),
      ),
      // Floating Action Button (FAB) or Support FAB for Chatbot
      floatingActionButton: _currentIndex != 2 && _currentIndex != 1
          ? SizedBox(
              width: 48,
              height: 48,
              child: FloatingActionButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ChatbotScreen()),
                  );
                },
                backgroundColor: AppColors.primaryForest,
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Badge(
                  isLabelVisible: chatProvider.hasUnreadMessages,
                  backgroundColor: AppColors.errorRed,
                  child: const Icon(
                    LucideIcons.messageSquare,
                    color: AppColors.accentLime,
                    size: 20,
                  ),
                ),
              ),
            )
          : null,
      bottomNavigationBar: SafeArea(
        child: Container(
          height: 72,
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          decoration: BoxDecoration(
            color: const Color(0xFF022E1F), // Extra deep forest green
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 12,
                spreadRadius: 1,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildNavItem(0, LucideIcons.home, context.tr('nav_home')),
                _buildNavItem(1, LucideIcons.lock, context.tr('nav_budgeting')),
                _buildCenterFundButton(),
                _buildNavItem(3, LucideIcons.history, context.tr('nav_history')),
                _buildNavItem(4, LucideIcons.user, context.tr('nav_profile')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopSideNav(BuildContext context, bool isDark, TextTheme textTheme, AuthProvider authProvider) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      width: _isSideNavCollapsed ? 76 : 240,
      color: isDark ? const Color(0xFF13191B) : AppColors.primaryForest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Logo
          Padding(
            padding: const EdgeInsets.only(top: 24.0, left: 16.0, right: 16.0, bottom: 20.0),
            child: Row(
              mainAxisAlignment: _isSideNavCollapsed ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
              children: [
                if (!_isSideNavCollapsed) ...[
                  const Icon(LucideIcons.wallet, color: AppColors.accentLime, size: 22),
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
                  const Icon(LucideIcons.wallet, color: AppColors.accentLime, size: 24),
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
                _buildDesktopSideNavItem(
                  index: 0,
                  icon: LucideIcons.home,
                  label: context.tr('nav_home_dashboard'),
                  isActive: _currentIndex == 0,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildDesktopSideNavItem(
                  index: 1,
                  icon: LucideIcons.lock,
                  label: context.tr('nav_budget_pool'),
                  isActive: _currentIndex == 1,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildDesktopSideNavItem(
                  index: 2,
                  icon: LucideIcons.plusCircle,
                  label: context.tr('nav_fund_wallet'),
                  isActive: _currentIndex == 2,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildDesktopSideNavItem(
                  index: 3,
                  icon: LucideIcons.history,
                  label: context.tr('nav_vending_history'),
                  isActive: _currentIndex == 3,
                  isDark: isDark,
                  textTheme: textTheme,
                ),
                const SizedBox(height: 8),
                _buildDesktopSideNavItem(
                  index: 4,
                  icon: LucideIcons.user,
                  label: context.tr('nav_user_profile'),
                  isActive: _currentIndex == 4,
                  isDark: isDark,
                  textTheme: textTheme,
                ),

                // Admin Console link if user is an admin or staff member
                if (authProvider.isAdmin || authProvider.isStaff) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0),
                    child: Divider(height: 1, thickness: 1, color: Colors.white12),
                  ),
                  _buildDesktopSideNavItem(
                    index: -2, // Unique index trigger
                    icon: authProvider.isSupport ? LucideIcons.headphones : LucideIcons.shieldCheck,
                    label: authProvider.isSupport ? 'Support Desk' : context.tr('nav_admin_console'),
                    isActive: false,
                    isDark: isDark,
                    textTheme: textTheme,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => authProvider.isSupport
                              ? const SupportConsoleScreen()
                              : const AdminConsoleScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),

          // Collapse/Expand toggle at bottom
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              children: [
                _buildDesktopSideNavItem(
                  index: -3,
                  icon: LucideIcons.messageSquare,
                  label: context.tr('nav_ai_chatbot'),
                  isActive: false,
                  isDark: isDark,
                  textTheme: textTheme,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ChatbotScreen()),
                    );
                  },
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
                        _isSideNavCollapsed ? LucideIcons.chevronRight : LucideIcons.chevronLeft,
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

  Widget _buildDesktopSideNavItem({
    required int index,
    required IconData icon,
    required String label,
    required bool isActive,
    required bool isDark,
    required TextTheme textTheme,
    VoidCallback? onTap,
  }) {
    final activeBgColor = isDark ? AppColors.primaryForest : Colors.white;
    final activeTextColor = isDark ? Colors.white : AppColors.primaryForest;
    final inactiveTextColor = Colors.white.withValues(alpha: 0.7);

    final Widget child = InkWell(
      onTap: onTap ?? () => onTabSelected(index),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 48,
        padding: EdgeInsets.symmetric(horizontal: _isSideNavCollapsed ? 0 : 16),
        decoration: BoxDecoration(
          color: isActive ? activeBgColor : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: _isSideNavCollapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
          children: [
            Icon(
              icon,
              color: isActive ? activeTextColor : inactiveTextColor,
              size: 20,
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
      return Tooltip(
        message: label,
        child: child,
      );
    }

    return child;
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final bool isActive = _currentIndex == index;
    return GestureDetector(
      onTap: () => onTabSelected(index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            color: isActive ? AppColors.accentLime : AppColors.textLightGrey.withValues(alpha: 0.6),
            size: 24,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isActive ? AppColors.accentLime : AppColors.textLightGrey.withValues(alpha: 0.6),
              fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterFundButton() {
    return GestureDetector(
      onTap: () => onTabSelected(2),
      child: Transform.translate(
        offset: const Offset(0, -6),
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: AppColors.accentLime,
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFF022E1F),
              width: 3,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.accentLime.withValues(alpha: 0.3),
                blurRadius: 6,
                spreadRadius: 1,
                offset: const Offset(0, 3),
              )
            ],
          ),
          child: const Center(
            child: Icon(
              LucideIcons.wallet,
              color: Color(0xFF022E1F),
              size: 22,
            ),
          ),
        ),
      ),
    );
  }
}


