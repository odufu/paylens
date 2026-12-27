import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/app_action_router.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/theme/theme_provider.dart';
import 'package:mspay/core/presentation/widgets/coachmark_modal.dart';
import 'package:mspay/core/presentation/widgets/language_picker_sheet.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/wallet/data/models/transaction_model.dart';
import 'package:mspay/features/wallet/presentation/pages/transfer_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/transaction_history_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/transaction_receipt_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/budget_screen.dart';
import 'package:mspay/features/wallet/presentation/widgets/bonus_rules_modal.dart';
import 'package:mspay/features/utilities/presentation/pages/airtime_data_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/electricity_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/cable_tv_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/betting_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/waec_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/jamb_screen.dart';
import 'package:mspay/features/dashboard/presentation/pages/main_navigation_holder.dart';
import 'package:mspay/features/utilities/presentation/pages/bulk_disburser_screen.dart';
import 'package:mspay/features/notifications/presentation/pages/notification_screen.dart';
import 'package:mspay/features/notifications/presentation/state/notification_provider.dart';
import 'package:mspay/features/profile/presentation/pages/admin_console_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late PageController _pageController;
  int _currentPage = 0;
  Timer? _sliderTimer;
  Timer? _coachmarkTimer;
  final GlobalKey _mobileLangKey = GlobalKey();
  final GlobalKey _desktopLangKey = GlobalKey();

  static const String _androidApkUrl = 'https://paylenze.com/PayLenze.apk';

  Future<void> _downloadAndroidApk() async {
    final url = Uri.parse(_androidApkUrl);
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(url, mode: LaunchMode.platformDefault);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not start APK download. Please try again.'),
          backgroundColor: AppColors.errorRed,
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _startSliderTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _coachmarkTimer = Timer(const Duration(milliseconds: 650), () {
        if (!mounted) return;
        final auth = Provider.of<AuthProvider>(context, listen: false);
        if (auth.isAdmin || auth.isSupport) return;
        final isDesktop = MediaQuery.of(context).size.width >= 900;
        final targetKey = isDesktop ? _desktopLangKey : _mobileLangKey;
        CoachmarkModal.show(
          context,
          tipId: 'home_language_selector',
          targetKey: targetKey,
          title: context.trRead('tip_lang_title'),
          message: context.trRead('tip_lang_body'),
          primaryActionLabel: context.trRead('tip_lang_cta'),
          onPrimaryAction: () {
            if (mounted) LanguagePickerSheet.show(context);
          },
          placement: CoachmarkPlacement.bottom,
          gap: 54,
        );
      });
    });
  }

  String _formatWalletIdLocal(String? rawPhone) {
    if (rawPhone == null || rawPhone.trim().isEmpty) return '';
    final normalized = PhoneUtils.normalize(rawPhone);
    if (normalized.startsWith('+234') && normalized.length == 14) {
      return '0${normalized.substring(4)}';
    }
    return rawPhone.trim();
  }

  @override
  void dispose() {
    _sliderTimer?.cancel();
    _coachmarkTimer?.cancel();
    if (CoachmarkModal.activeTipId == 'home_language_selector') {
      CoachmarkModal.dismissActive(markSessionDismissed: false, defer: true);
    }
    _pageController.dispose();
    super.dispose();
  }

  void _startSliderTimer() {
    _sliderTimer?.cancel();
    _sliderTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final provider = Provider.of<WalletProvider>(context, listen: false);
      final langCode = Provider.of<LocaleProvider>(context, listen: false).code;
      final banners = provider.bannersForLanguage(langCode);
      if (banners.isNotEmpty) {
        if (_currentPage < banners.length - 1) {
          _currentPage++;
        } else {
          _currentPage = 0;
        }
        if (_pageController.hasClients) {
          _pageController.animateToPage(
            _currentPage,
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOut,
          );
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final walletProvider = Provider.of<WalletProvider>(context);
    final authProvider = Provider.of<AuthProvider>(context);
    final notifProvider = Provider.of<NotificationProvider>(context, listen: false);
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Keep persistent unread KYC notification & language synced until verification completes
    final currentLang = Provider.of<LocaleProvider>(context).code;
    final shouldRequireKycNotif = authProvider.isAuthenticated && !walletProvider.kycVerified;
    if (notifProvider.hasUnreadKycAlert != shouldRequireKycNotif || notifProvider.languageCode != currentLang) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          notifProvider.syncLanguage(currentLang);
          notifProvider.syncKycAlert(kycVerified: !shouldRequireKycNotif);
        }
      });
    }

    final myWalletId = _formatWalletIdLocal(authProvider.user?.phone);

    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;

    if (isDesktop) {
      return _buildDesktopDashboard(
        context,
        walletProvider,
        authProvider,
        textTheme,
        isDark,
        myWalletId: myWalletId,
      );
    }

    final initials = authProvider.userFullName
        .split(' ')
        .map((e) => e.isNotEmpty ? e[0] : '')
        .join()
        .toUpperCase();
    final shortInitials = initials.substring(
      0,
      initials.length > 2 ? 2 : initials.length,
    );

    final headerGradient = isDark
        ? const [Color(0xFF0A2E21), Color(0xFF0C1A16), Color(0xFF0F1115)]
        : const [Color(0xFF004B30), Color(0xFF003723), Color(0xFF002417)];
    final appBarBg = isDark ? const Color(0xFF0A2E21) : const Color(0xFF004B30);
    final bodyCanvasColor = isDark ? const Color(0xFF0F1115) : const Color(0xFFF3F6F4);
    final cardSurface = isDark ? const Color(0xFF161920) : Colors.white;
    final cardBorder = isDark ? const Color(0xFF262B36) : const Color(0xFFE3EAE6);
    final sectionTitleColor = isDark ? const Color(0xFF949DAA) : const Color(0xFF53635C);

    Widget buildHeaderBlock({bool isPlaceholder = false}) {
      return ClipRRect(
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(30),
          bottomRight: Radius.circular(30),
        ),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: headerGradient,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              // Subtle ambient glow orbs for depth
              Positioned(
                top: -40,
                right: -30,
                child: IgnorePointer(
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          AppColors.accentLime.withValues(alpha: isDark ? 0.08 : 0.13),
                          AppColors.accentLime.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 24,
                left: -50,
                child: IgnorePointer(
                  child: Container(
                    width: 140,
                    height: 140,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          const Color(0xFF10B981).withValues(alpha: isDark ? 0.09 : 0.12),
                          const Color(0xFF10B981).withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 10.0, 16.0, 22.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Modern Dual-Balance Glass Card (Main + Transfer + Cashback)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: isDark ? 0.05 : 0.08),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: isDark ? 0.1 : 0.15),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.14),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: walletProvider.kycVerified
                                            ? const Color(0xFF34D399)
                                            : AppColors.accentLime,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      context.tr('wallet_balance'),
                                      style: textTheme.bodySmall?.copyWith(
                                        color: Colors.white.withValues(alpha: 0.8),
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ],
                                ),
                                GestureDetector(
                                  onTap: walletProvider.toggleBalanceVisibility,
                                  child: Container(
                                    padding: const EdgeInsets.all(7),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white.withValues(alpha: 0.08),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.12),
                                      ),
                                    ),
                                    child: Icon(
                                      walletProvider.isBalanceVisible
                                          ? LucideIcons.eye
                                          : LucideIcons.eyeOff,
                                      color: AppColors.accentLime,
                                      size: 15,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          walletProvider.isBalanceVisible
                                              ? CurrencyFormatter.format(walletProvider.balance)
                                              : '₦ ••••••',
                                          style: textTheme.headlineMedium?.copyWith(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 30,
                                            letterSpacing: -0.6,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ),
                                      if (myWalletId.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        GestureDetector(
                                          onTap: () {
                                            Clipboard.setData(ClipboardData(text: myWalletId));
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(context.trRead('wallet_id_copied')),
                                                backgroundColor: AppColors.primaryForest,
                                                duration: const Duration(seconds: 2),
                                              ),
                                            );
                                          },
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                context.tr('wallet_id', {'id': myWalletId}),
                                                style: TextStyle(
                                                  color: Colors.white.withValues(alpha: 0.68),
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(
                                                LucideIcons.copy,
                                                size: 11,
                                                color: AppColors.accentLime.withValues(alpha: 0.85),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                // Transfer button close to balance
                                Material(
                                  color: AppColors.accentLime,
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(builder: (_) => const TransferScreen()),
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.arrowUpRight,
                                            size: 16,
                                            color: Color(0xFF003824),
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            context.tr('transfer'),
                                            style: const TextStyle(
                                              color: Color(0xFF003824),
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Container(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                            const SizedBox(height: 12),
                            // Cashback Balance Row with Coins icon
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openCashbackModal(context, walletProvider),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accentLime.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.accentLime.withValues(alpha: 0.2),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: AppColors.accentLime.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(
                                        LucideIcons.coins,
                                        color: AppColors.accentLime,
                                        size: 17,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            context.tr('cashback_balance'),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            walletProvider.loyaltyPoints > 0
                                                ? context.tr('cashback_pts_ready', {'pts': '${walletProvider.loyaltyPoints}'})
                                                : context.tr('cashback_subtitle'),
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.65),
                                              fontSize: 10.5,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      walletProvider.isBalanceVisible
                                          ? CurrencyFormatter.format(walletProvider.cashbackBalance)
                                          : '₦ ••••',
                                      style: const TextStyle(
                                        color: AppColors.accentLime,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      LucideIcons.chevronRight,
                                      color: AppColors.accentLime.withValues(alpha: 0.8),
                                      size: 15,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            // Bonus Balance Pill (tap to open unlock rules & progress bars)
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => BonusRulesModal.show(
                                context,
                                bonusBalance: walletProvider.bonusBalance,
                                cashbackBalance: walletProvider.cashbackBalance,
                                rules: walletProvider.bonusRules,
                                isBalanceVisible: walletProvider.isBalanceVisible,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.accentLime.withValues(alpha: 0.28),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryForest,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: AppColors.accentLime.withValues(alpha: 0.45),
                                        ),
                                      ),
                                      child: const Icon(
                                        LucideIcons.gift,
                                        color: AppColors.accentLime,
                                        size: 17,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            context.tr('bonus_balance'),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            walletProvider.bonusRules.any((r) => r.status == 'active')
                                                ? '${walletProvider.bonusRules.where((r) => r.status == 'active').length} active unlock task(s)'
                                                : context.tr('bonus_subtitle'),
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.68),
                                              fontSize: 10.5,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      walletProvider.isBalanceVisible
                                          ? CurrencyFormatter.format(walletProvider.bonusBalance)
                                          : '₦ ••••',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      LucideIcons.chevronRight,
                                      color: AppColors.accentLime.withValues(alpha: 0.85),
                                      size: 15,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      isPlaceholder
                          ? const SizedBox(height: 100)
                          : _buildMarketingSlider(context, walletProvider),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: bodyCanvasColor,
      appBar: AppBar(
        backgroundColor: appBarBg,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            GestureDetector(
              onTap: () {
                context
                    .findAncestorStateOfType<MainNavigationHolderState>()
                    ?.onTabSelected(4);
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: authProvider.avatarUrl != null &&
                        authProvider.avatarUrl!.isNotEmpty
                    ? Image.network(
                        authProvider.avatarUrl!,
                        width: 32,
                        height: 32,
                        fit: BoxFit.cover,
                        errorBuilder: (c, e, s) => _buildInitialsAvatar(shortInitials),
                      )
                    : _buildInitialsAvatar(shortInitials),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('hello_name', {'name': authProvider.userFullName.split(' ').first}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (authProvider.isAdmin || authProvider.isStaff)
            IconButton(
              tooltip: context.tr('nav_admin_console'),
              icon: const Icon(
                LucideIcons.shieldCheck,
                color: AppColors.accentLime,
                size: 20,
              ),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AdminConsoleScreen()),
                );
              },
            ),
          // Language Switcher (anchored for CoachmarkModal instructional arrow)
          Consumer<LocaleProvider>(
            builder: (context, localeProvider, _) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: InkWell(
                key: _mobileLangKey,
                borderRadius: BorderRadius.circular(18),
                onTap: () => LanguagePickerSheet.show(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.accentLime.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.globe, color: AppColors.accentLime, size: 14),
                      const SizedBox(width: 4),
                      Text(
                        localeProvider.shortCode,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          // Dark / Light Mode Toggle
          IconButton(
            tooltip: context.tr(isDark ? 'switch_light_mode' : 'switch_dark_mode'),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              minimumSize: const Size(34, 34),
              maximumSize: const Size(34, 34),
              padding: EdgeInsets.zero,
            ),
            icon: Icon(
              isDark ? LucideIcons.sun : LucideIcons.moon,
              color: isDark ? AppColors.accentLime : AppColors.textLight,
              size: 17,
            ),
            onPressed: () {
              Provider.of<ThemeProvider>(context, listen: false).toggleTheme(!isDark);
            },
          ),
          const SizedBox(width: 4),
          if (kIsWeb) ...[
            IconButton(
              tooltip: context.tr('download_apk'),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                minimumSize: const Size(34, 34),
                padding: const EdgeInsets.all(8),
              ),
              icon: const Icon(
                LucideIcons.download,
                color: AppColors.textLight,
                size: 18,
              ),
              onPressed: _downloadAndroidApk,
            ),
            const SizedBox(width: 4),
          ],
          // Notification Bell
          Consumer<NotificationProvider>(
            builder: (context, notifProvider, child) {
              final count = notifProvider.unreadCount;
              return GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const NotificationScreen(),
                    ),
                  );
                },
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(right: 16),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      child: const Icon(
                        LucideIcons.bell,
                        color: AppColors.textLight,
                        size: 18,
                      ),
                    ),
                    if (count > 0)
                      Positioned(
                        top: 2,
                        right: 14,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: AppColors.errorRed,
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 14,
                            minHeight: 14,
                          ),
                          child: Text(
                            '$count',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 7,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Stack(
          children: [
            Column(
              children: [
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: buildHeaderBlock(isPlaceholder: true),
                ),
                // CONTENT CANVAS
                Transform.translate(
                  offset: const Offset(0, -10),
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: bodyCanvasColor,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(28),
                        topRight: Radius.circular(28),
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 88),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Circular Services Shortcuts Card (Grid of 8 items in 2 rows)
                        Container(
                          decoration: BoxDecoration(
                            color: cardSurface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: cardBorder, width: 1),
                            boxShadow: isDark
                                ? []
                                : [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.045),
                                      blurRadius: 14,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                          ),
                          padding: const EdgeInsets.fromLTRB(12, 16, 12, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Text(
                                  context.tr('services'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: sectionTitleColor,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                children: [
                                  _FlareServiceIconItem(
                                    icon: LucideIcons.lock,
                                    label: context.tr('svc_budgeting'),
                                    color: const Color(0xFF10B981),
                                    customIconUrl: walletProvider.serviceIconUrl('budgeting'),
                                    seedOffset: 1,
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const BudgetScreen(
                                          isActive: true,
                                          autoStartTour: true,
                                        ),
                                      ),
                                    ),
                                  ),
                                  _FlareServiceIconItem(
                                    icon: LucideIcons.layers,
                                    label: context.tr('svc_bulk_sub'),
                                    color: const Color(0xFF14B8A6),
                                    customIconUrl: walletProvider.serviceIconUrl('bulk_sub'),
                                    seedOffset: 2,
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const BulkDisburserScreen(),
                                      ),
                                    ),
                                  ),
                                  _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.smartphone,
                                    label: context.tr('svc_airtime'),
                                    color: const Color(0xFF22C55E),
                                    customIconUrl: walletProvider.serviceIconUrl('airtime'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const AirtimeDataScreen(
                                          isData: false,
                                        ),
                                      ),
                                    ),
                                  ),
                                  _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.barChart2,
                                    label: context.tr('svc_data'),
                                    color: const Color(0xFF4285F4),
                                    customIconUrl: walletProvider.serviceIconUrl('data'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const AirtimeDataScreen(
                                          isData: true,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                children: [
                                  _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.zap,
                                    label: context.tr('svc_electricity'),
                                    color: const Color(0xFFF4B400),
                                    customIconUrl: walletProvider.serviceIconUrl('electricity'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const ElectricityScreen(),
                                      ),
                                    ),
                                  ),
                                  _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.tv,
                                    label: context.tr('svc_cable'),
                                    color: const Color(0xFFEF4444),
                                    customIconUrl: walletProvider.serviceIconUrl('cable_tv'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const CableTvScreen(),
                                      ),
                                    ),
                                  ),
                                  _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.gamepad2,
                                    label: context.tr('svc_betting'),
                                    color: const Color(0xFFA855F7),
                                    customIconUrl: walletProvider.serviceIconUrl('betting'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const BettingScreen(),
                                      ),
                                    ),
                                  ),
                                  _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.graduationCap,
                                    label: context.tr('svc_academic'),
                                    color: const Color(0xFFF97316),
                                    customIconUrl: walletProvider.serviceIconUrl('academic'),
                                    onTap: () =>
                                        _showAcademicPickerModal(context),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: cardSurface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: cardBorder, width: 1),
                            boxShadow: isDark
                                ? []
                                : [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.045),
                                      blurRadius: 14,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                          ),
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    context.tr('transactions'),
                                    style: TextStyle(
                                      color: sectionTitleColor,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const TransactionHistoryScreen(),
                                        ),
                                      );
                                    },
                                    child: Text(
                                      context.tr('view_all'),
                                      style: TextStyle(
                                        color: isDark
                                            ? AppColors.accentLime
                                            : AppColors.primaryForest,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              ListView.builder(
                                shrinkWrap: true,
                                padding: EdgeInsets.zero,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount:
                                    walletProvider.transactions.length > 3
                                    ? 3
                                    : walletProvider.transactions.length,
                                itemBuilder: (context, index) {
                                  final tx = walletProvider.transactions[index];
                                  return _buildTransactionItem(context, tx);
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            buildHeaderBlock(isPlaceholder: false),
          ],
        ),
      ),
    );
  }

  Widget _buildInitialsAvatar(String initials) {
    return Container(
      color: Colors.white24,
      alignment: Alignment.center,
      child: Text(
        initials.isNotEmpty ? initials : 'DN',
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: AppColors.accentLime,
        ),
      ),
    );
  }

  void _openCashbackModal(
    BuildContext context,
    WalletProvider walletProvider,
  ) {
    if (walletProvider.loyaltyPoints > 0) {
      _showRedeemPointsDialog(context, walletProvider);
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            const Icon(LucideIcons.coins, color: AppColors.accentLime),
            const SizedBox(width: 10),
            Text(
              ctx.tr('cashback_balance'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primaryForest.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.primaryForest.withValues(alpha: 0.2),
                ),
              ),
              child: Column(
                children: [
                  const Text(
                    'AVAILABLE CASHBACK',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textGrey,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    CurrencyFormatter.format(walletProvider.cashbackBalance),
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(ctx).brightness == Brightness.dark
                          ? AppColors.accentLime
                          : AppColors.primaryForest,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Earn outright cashback on eligible bills and subscriptions. Toggle "Apply Cashback Balance" during checkout to pay less with your wallet.',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(ctx).brightness == Brightness.dark
                    ? Colors.white70
                    : AppColors.textGrey,
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryForest,
              foregroundColor: Colors.white,
            ),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  void _showAcademicPickerModal(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 440),
      builder: (ctx) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161920) : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isDark
                ? const Color(0xFF262B36)
                : const Color(0xFFE3EAE6),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Academic Services',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Select an examination body to continue',
              style: TextStyle(
                fontSize: 12.5,
                color: isDark ? Colors.white60 : AppColors.textGrey,
              ),
            ),
            const SizedBox(height: 16),
            _buildAcademicOptionCard(
              ctx,
              isDark: isDark,
              icon: LucideIcons.graduationCap,
              color: const Color(0xFF0D9488),
              title: 'WAEC',
              subtitle: 'Result Checker & Registration PINs',
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const WaecScreen()),
                );
              },
            ),
            const SizedBox(height: 10),
            _buildAcademicOptionCard(
              ctx,
              isDark: isDark,
              icon: LucideIcons.award,
              color: const Color(0xFFF97316),
              title: 'JAMB',
              subtitle: 'UTME & Direct Entry e-PINs',
              onTap: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const JambScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAcademicOptionCard(
    BuildContext context, {
    required bool isDark,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.04)
              : const Color(0xFFF7F9F8),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.grey.shade200,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.14),
                border: Border.all(color: color.withValues(alpha: 0.45)),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white60 : AppColors.textGrey,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              size: 18,
              color: isDark ? Colors.white54 : AppColors.textGrey,
            ),
          ],
        ),
      ),
    );
  }

  void _showRedeemPointsDialog(
    BuildContext context,
    WalletProvider walletProvider,
  ) {
    final pointsController = TextEditingController(
      text: walletProvider.loyaltyPoints.toString(),
    );
    final GlobalKey<FormState> formKey = GlobalKey<FormState>();
    bool isRedeeming = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Theme.of(context).cardColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: const Row(
                children: [
                  Icon(LucideIcons.coins, color: AppColors.accentLime),
                  SizedBox(width: 10),
                  Text(
                    'Redeem Cashback',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                ],
              ),
              content: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Convert your earned Cashback directly to your wallet. ₦1.00 Cashback = ₦1.00 Naira.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white70
                            : AppColors.textGrey,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryForest.withValues(
                            alpha: 0.08,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.primaryForest.withValues(
                              alpha: 0.2,
                            ),
                          ),
                        ),
                        child: Column(
                          children: [
                            const Text(
                              'YOUR BALANCE',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textGrey,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '₦${walletProvider.loyaltyPoints}.00 Cashback',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryForest,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '= ₦${walletProvider.loyaltyPoints}.00 Naira Value',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textGrey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    TextFormField(
                      controller: pointsController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Cashback Amount to Redeem (₦)',
                        hintText: 'Enter amount to redeem',
                        prefixIcon: Icon(LucideIcons.coins),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Please enter points to redeem';
                        }
                        final int? p = int.tryParse(val.trim());
                        if (p == null || p <= 0) {
                          return 'Enter a valid positive number';
                        }
                        if (p > walletProvider.loyaltyPoints) {
                          return 'Insufficient points balance';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isRedeeming
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: AppColors.textGrey),
                  ),
                ),
                ElevatedButton(
                  onPressed: isRedeeming || walletProvider.loyaltyPoints <= 0
                      ? null
                      : () async {
                          if (formKey.currentState?.validate() ?? false) {
                            setDialogState(() {
                              isRedeeming = true;
                            });

                            final int points = int.parse(
                              pointsController.text.trim(),
                            );
                            final bool success = await walletProvider
                                .redeemPointsToCash(points);

                            if (context.mounted) {
                              Navigator.of(context).pop(); // Close dialog
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    success
                                        ? 'Successfully redeemed ₦$points.00 Cashback to your wallet!'
                                        : 'Failed to redeem cashback. Please try again.',
                                  ),
                                  backgroundColor: success
                                      ? AppColors.successGreen
                                      : AppColors.errorRed,
                                ),
                              );
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                  ),
                  child: isRedeeming
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text('Convert to Cash'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildPopularTransactionPill({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          border: Border.all(color: Colors.white12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.accentLime, size: 14),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCircularActionItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    String? customIconUrl,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasCustom = customIconUrl != null && customIconUrl.isNotEmpty;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: isDark ? 0.1 : 0.08),
                border: Border.all(
                  color: color.withValues(alpha: isDark ? 0.85 : 0.72),
                  width: 1.5,
                ),
              ),
              child: hasCustom
                  ? ClipOval(
                      child: Image.network(
                        customIconUrl,
                        width: 45,
                        height: 45,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) =>
                            Center(child: Icon(icon, color: color, size: 20)),
                      ),
                    )
                  : Center(child: Icon(icon, color: color, size: 20)),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isDark ? const Color(0xFFE6EAF0) : const Color(0xFF1A2420),
                fontWeight: FontWeight.w600,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransactionItem(BuildContext context, TransactionModel tx) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCredit = tx.amount > 0;
    final lowerTitle = tx.title.toLowerCase();

    IconData itemIcon = LucideIcons.dollarSign;
    Color iconBg = AppColors.primaryForest.withValues(alpha: isDark ? 0.25 : 0.08);
    Color iconColor = isDark ? const Color(0xFF34D399) : AppColors.primaryForest;

    if (tx.category == TransactionCategory.budget || lowerTitle.contains('budget')) {
      itemIcon = tx.status == TransactionStatus.locked
          ? LucideIcons.calendarClock
          : LucideIcons.walletCards;
      iconColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
      iconBg = iconColor.withValues(alpha: 0.14);
    } else if (tx.category == TransactionCategory.transfers || lowerTitle.contains('transfer')) {
      itemIcon = isCredit ? LucideIcons.arrowDownLeft : LucideIcons.arrowUpRight;
      iconColor = isCredit
          ? (isDark ? const Color(0xFF34D399) : AppColors.successGreen)
          : (isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB));
      iconBg = iconColor.withValues(alpha: 0.14);
    } else if (lowerTitle.contains('funding') ||
        lowerTitle.contains('paystack') ||
        lowerTitle.contains('monnify') ||
        lowerTitle.contains('wema')) {
      itemIcon = LucideIcons.wallet;
      iconColor = isDark ? const Color(0xFF34D399) : AppColors.successGreen;
      iconBg = iconColor.withValues(alpha: 0.14);
    } else if (lowerTitle.contains('top-up') || lowerTitle.contains('mtn') || lowerTitle.contains('airtime') || lowerTitle.contains('data')) {
      itemIcon = LucideIcons.phone;
      iconColor = const Color(0xFFD97706);
      iconBg = iconColor.withValues(alpha: 0.14);
    } else if (lowerTitle.contains('tv') || lowerTitle.contains('dstv') || lowerTitle.contains('cable')) {
      itemIcon = LucideIcons.tv;
      iconColor = const Color(0xFFA855F7);
      iconBg = iconColor.withValues(alpha: 0.14);
    } else if (lowerTitle.contains('electricity') || lowerTitle.contains('power')) {
      itemIcon = LucideIcons.zap;
      iconColor = const Color(0xFFF59E0B);
      iconBg = iconColor.withValues(alpha: 0.14);
    } else if (lowerTitle.contains('spotify')) {
      itemIcon = LucideIcons.music;
      iconColor = const Color(0xFF22C55E);
      iconBg = iconColor.withValues(alpha: 0.14);
    } else if (lowerTitle.contains('purchase') || lowerTitle.contains('godaddy')) {
      itemIcon = LucideIcons.globe;
      iconColor = const Color(0xFF0EA5E9);
      iconBg = iconColor.withValues(alpha: 0.14);
    }

    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dateLabel = '${tx.date.day} ${months[tx.date.month - 1]}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isDark ? const Color(0xFF1C2029) : const Color(0xFFF6F9F7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isDark ? const Color(0xFF262B36) : const Color(0xFFEAF0EC),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TransactionReceiptScreen(transaction: tx),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
                  child: Icon(itemIcon, color: iconColor, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tx.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: isDark ? const Color(0xFFE6EAF0) : const Color(0xFF15201B),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$dateLabel • ${tx.subtitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      (isCredit ? '+' : '-') +
                          CurrencyFormatter.format(tx.amount.abs()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Builder(builder: (_) {
                      String badgeText = context.tr('status_success');
                      Color badgeColor = isDark ? const Color(0xFF4ADE80) : AppColors.successGreen;
                      if (tx.status == TransactionStatus.locked) {
                        badgeText = context.tr('status_scheduled');
                        badgeColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
                      } else if (tx.status == TransactionStatus.pending) {
                        badgeText = context.tr('status_pending');
                        badgeColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
                      } else if (tx.status == TransactionStatus.cancelled) {
                        badgeText = context.tr('status_released');
                        badgeColor = isDark ? const Color(0xFF9CA3AF) : AppColors.textGrey;
                      } else if (tx.status == TransactionStatus.failed) {
                        badgeText = context.tr('status_failed');
                        badgeColor = isDark ? const Color(0xFFF87171) : AppColors.errorRed;
                      }
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            color: badgeColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 8.5,
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMarketingSlider(
    BuildContext context,
    WalletProvider walletProvider,
  ) {
    final langCode = Provider.of<LocaleProvider>(context).code;
    final banners = walletProvider.bannersForLanguage(langCode);
    if (banners.isEmpty) {
      return const SizedBox.shrink();
    }
    if (_currentPage >= banners.length) {
      _currentPage = 0;
    }

    return Container(
      height: 100,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              itemCount: banners.length,
              onPageChanged: (index) {
                setState(() {
                  _currentPage = index;
                });
              },
              itemBuilder: (context, index) {
                final banner = banners[index];
                return GestureDetector(
                  onTap: () => _handleBannerTap(
                    context,
                    banner,
                    walletProvider,
                  ),
                  child: CachedNetworkImage(
                    imageUrl: banner['image_url'] ?? '',
                    fit: BoxFit.cover,
                    placeholder: (context, url) => Container(
                      color: AppColors.primaryForest,
                      child: const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accentLime,
                          ),
                        ),
                      ),
                    ),
                    errorWidget: (context, url, error) => Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [AppColors.primaryForest, Color(0xFF0A4D35)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.accentLime.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              LucideIcons.sparkles,
                              color: AppColors.accentLime,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              (banner['title']?.toString().isNotEmpty == true)
                                  ? banner['title'].toString()
                                  : 'PayLenze Update',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Icon(
                            LucideIcons.chevronRight,
                            color: AppColors.accentLime,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            // Dot Indicator Overlays
            Positioned(
              bottom: 12,
              right: 20,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  banners.length,
                  (index) => Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: _currentPage == index ? 14 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: _currentPage == index
                          ? AppColors.accentLime
                          : Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopDashboard(
    BuildContext context,
    WalletProvider walletProvider,
    AuthProvider authProvider,
    TextTheme textTheme,
    bool isDark, {
    required String myWalletId,
  }) {
    final initials = authProvider.userFullName
        .split(' ')
        .map((e) => e.isNotEmpty ? e[0] : '')
        .join()
        .toUpperCase();
    final shortInitials = initials.substring(
      0,
      initials.length > 2 ? 2 : initials.length,
    );

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F1115) : const Color(0xFFF3F6F4),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              children: [
                GestureDetector(
                  onTap: () {
                    context
                        .findAncestorStateOfType<MainNavigationHolderState>()
                        ?.onTabSelected(4);
                  },
                  child: Tooltip(
                    message: 'View or update profile photo',
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.accentLime, width: 1.5),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: authProvider.avatarUrl != null &&
                                authProvider.avatarUrl!.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: authProvider.avatarUrl!,
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                                placeholder: (context, url) => Container(
                                  color: AppColors.primaryForest,
                                  child: const Center(
                                    child: SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.accentLime),
                                    ),
                                  ),
                                ),
                                errorWidget: (context, url, error) => _buildInitialsAvatar(shortInitials),
                              )
                            : _buildInitialsAvatar(shortInitials),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('welcome_back'),
                      style: textTheme.bodySmall?.copyWith(
                        color: isDark ? Colors.white60 : AppColors.textGrey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      authProvider.userFullName,
                      style: textTheme.titleLarge?.copyWith(
                        color: isDark ? Colors.white : AppColors.textDark,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (authProvider.isAdmin || authProvider.isStaff) ...[
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const AdminConsoleScreen()),
                      );
                    },
                    icon: const Icon(LucideIcons.shieldCheck, size: 16),
                    label: const Text('Admin Console'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accentLime,
                      foregroundColor: AppColors.primaryForest,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                // Desktop Language Switcher (anchored for CoachmarkModal instructional arrow)
                Consumer<LocaleProvider>(
                  builder: (context, localeProvider, _) => InkWell(
                    key: _desktopLangKey,
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => LanguagePickerSheet.show(context),
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? Colors.white12 : Colors.grey.shade300,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.globe,
                            size: 16,
                            color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${localeProvider.language.nativeName} (${localeProvider.shortCode})',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white : AppColors.textDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // Desktop Dark / Light Mode Toggle
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.03),
                    border: Border.all(
                      color: isDark ? Colors.white10 : Colors.grey.shade200,
                    ),
                  ),
                  child: IconButton(
                    tooltip: context.tr(isDark ? 'switch_light_mode' : 'switch_dark_mode'),
                    onPressed: () {
                      Provider.of<ThemeProvider>(context, listen: false).toggleTheme(!isDark);
                    },
                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                    padding: const EdgeInsets.all(10),
                    icon: Icon(
                      isDark ? LucideIcons.sun : LucideIcons.moon,
                      color: isDark ? AppColors.accentLime : AppColors.textDark,
                      size: 19,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (kIsWeb) ...[
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.03),
                      border: Border.all(
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                      ),
                    ),
                    child: IconButton(
                      tooltip: 'Download Android App (APK)',
                      onPressed: _downloadAndroidApk,
                      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                      padding: const EdgeInsets.all(10),
                      icon: Icon(
                        LucideIcons.download,
                        color: isDark ? Colors.white : AppColors.textDark,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                // Notification Bell
                Consumer<NotificationProvider>(
                  builder: (context, notifProvider, child) {
                    final count = notifProvider.unreadCount;
                    return GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const NotificationScreen()),
                        );
                      },
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03),
                              border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
                            ),
                            child: Icon(
                              LucideIcons.bell,
                              color: isDark ? Colors.white : AppColors.textDark,
                              size: 20,
                            ),
                          ),
                          if (count > 0)
                            Positioned(
                              top: -2,
                              right: -2,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(color: AppColors.errorRed, shape: BoxShape.circle),
                                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                                child: Text(
                                  '$count',
                                  style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 32),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left Column (flex: 3)
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Modern Dual-Balance Wallet Hero Card
                      ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF00482E), Color(0xFF00321F), Color(0xFF001F14)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.12),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              Positioned(
                                top: -50,
                                right: -40,
                                child: IgnorePointer(
                                  child: Container(
                                    width: 220,
                                    height: 220,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: [
                                          AppColors.accentLime.withValues(alpha: 0.11),
                                          AppColors.accentLime.withValues(alpha: 0.0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(26.0),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    // Main Balance Panel
                                    Expanded(
                                      flex: 3,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                width: 8,
                                                height: 8,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: walletProvider.kycVerified
                                                      ? const Color(0xFF34D399)
                                                      : AppColors.accentLime,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                context.tr('wallet_balance'),
                                                style: const TextStyle(
                                                  color: Colors.white70,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  letterSpacing: 0.3,
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              GestureDetector(
                                                onTap: walletProvider.toggleBalanceVisibility,
                                                child: Container(
                                                  padding: const EdgeInsets.all(6),
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: Colors.white.withValues(alpha: 0.08),
                                                    border: Border.all(
                                                      color: Colors.white.withValues(alpha: 0.1),
                                                    ),
                                                  ),
                                                  child: Icon(
                                                    walletProvider.isBalanceVisible
                                                        ? LucideIcons.eye
                                                        : LucideIcons.eyeOff,
                                                    color: AppColors.accentLime,
                                                    size: 16,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Row(
                                            crossAxisAlignment: CrossAxisAlignment.center,
                                            children: [
                                              Expanded(
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  alignment: Alignment.centerLeft,
                                                  child: Text(
                                                    walletProvider.isBalanceVisible
                                                        ? CurrencyFormatter.format(walletProvider.balance)
                                                        : '₦ ••••••',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 36,
                                                      fontWeight: FontWeight.w800,
                                                      letterSpacing: -0.8,
                                                      fontFeatures: [FontFeature.tabularFigures()],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Material(
                                                color: AppColors.accentLime,
                                                borderRadius: BorderRadius.circular(14),
                                                child: InkWell(
                                                  borderRadius: BorderRadius.circular(14),
                                                  onTap: () {
                                                    Navigator.of(context).push(
                                                      MaterialPageRoute(builder: (_) => const TransferScreen()),
                                                    );
                                                  },
                                                  child: Padding(
                                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                                    child: Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        const Icon(LucideIcons.arrowUpRight, size: 16, color: Color(0xFF003824)),
                                                        const SizedBox(width: 6),
                                                        Text(
                                                          context.tr('transfer'),
                                                          style: const TextStyle(
                                                            color: Color(0xFF003824),
                                                            fontSize: 13,
                                                            fontWeight: FontWeight.w800,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          if (myWalletId.isNotEmpty)
                                            GestureDetector(
                                              onTap: () {
                                                Clipboard.setData(ClipboardData(text: myWalletId));
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(
                                                    content: Text('Wallet ID copied!'),
                                                    backgroundColor: AppColors.primaryForest,
                                                    duration: Duration(seconds: 2),
                                                  ),
                                                );
                                              },
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    'Wallet ID: $myWalletId',
                                                    style: TextStyle(
                                                      color: Colors.white.withValues(alpha: 0.72),
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Icon(
                                                    LucideIcons.copy,
                                                    size: 12,
                                                    color: AppColors.accentLime.withValues(alpha: 0.85),
                                                  ),
                                                ],
                                              ),
                                            )
                                          else
                                            Text(
                                              walletProvider.kycVerified
                                                  ? context.tr('tier2_desktop_hint')
                                                  : context.tr('tier1_desktop_hint'),
                                              style: TextStyle(
                                                color: Colors.white.withValues(alpha: 0.62),
                                                fontSize: 12,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      width: 1,
                                      height: 82,
                                      margin: const EdgeInsets.symmetric(horizontal: 20),
                                      color: Colors.white.withValues(alpha: 0.12),
                                    ),
                                    // Cashback Balance Panel
                                    Expanded(
                                      flex: 2,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(18),
                                        onTap: () => _openCashbackModal(context, walletProvider),
                                        child: Container(
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                            color: AppColors.accentLime.withValues(alpha: 0.08),
                                            borderRadius: BorderRadius.circular(18),
                                            border: Border.all(
                                              color: AppColors.accentLime.withValues(alpha: 0.24),
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets.all(7),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.accentLime.withValues(alpha: 0.16),
                                                      borderRadius: BorderRadius.circular(9),
                                                    ),
                                                    child: const Icon(
                                                      LucideIcons.coins,
                                                      color: AppColors.accentLime,
                                                      size: 16,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      context.tr('cashback_balance'),
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 10),
                                              Text(
                                                walletProvider.isBalanceVisible
                                                    ? CurrencyFormatter.format(walletProvider.cashbackBalance)
                                                    : '₦ ••••',
                                                style: const TextStyle(
                                                  color: AppColors.accentLime,
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w800,
                                                  fontFeatures: [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      walletProvider.loyaltyPoints > 0
                                                          ? '+₦${walletProvider.loyaltyPoints} pts to redeem'
                                                          : 'Apply on checkout',
                                                      style: TextStyle(
                                                        color: Colors.white.withValues(alpha: 0.65),
                                                        fontSize: 11,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  Icon(
                                                    LucideIcons.chevronRight,
                                                    size: 14,
                                                    color: AppColors.accentLime.withValues(alpha: 0.8),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      flex: 2,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(18),
                                        onTap: () => BonusRulesModal.show(
                                          context,
                                          bonusBalance: walletProvider.bonusBalance,
                                          cashbackBalance: walletProvider.cashbackBalance,
                                          rules: walletProvider.bonusRules,
                                          isBalanceVisible: walletProvider.isBalanceVisible,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.06),
                                            borderRadius: BorderRadius.circular(18),
                                            border: Border.all(
                                              color: AppColors.accentLime.withValues(alpha: 0.28),
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets.all(7),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.primaryForest,
                                                      borderRadius: BorderRadius.circular(9),
                                                      border: Border.all(
                                                        color: AppColors.accentLime.withValues(alpha: 0.45),
                                                      ),
                                                    ),
                                                    child: const Icon(
                                                      LucideIcons.gift,
                                                      color: AppColors.accentLime,
                                                      size: 16,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      context.tr('bonus_balance'),
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 10),
                                              Text(
                                                walletProvider.isBalanceVisible
                                                    ? CurrencyFormatter.format(walletProvider.bonusBalance)
                                                    : '₦ ••••',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w800,
                                                  fontFeatures: [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      walletProvider.bonusRules.any((r) => r.status == 'active')
                                                          ? '${walletProvider.bonusRules.where((r) => r.status == 'active').length} active task(s)'
                                                          : context.tr('bonus_subtitle'),
                                                      style: TextStyle(
                                                        color: Colors.white.withValues(alpha: 0.68),
                                                        fontSize: 11,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  Icon(
                                                    LucideIcons.chevronRight,
                                                    size: 14,
                                                    color: AppColors.accentLime.withValues(alpha: 0.85),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      // Services Grid
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF161920) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: isDark ? const Color(0xFF262B36) : const Color(0xFFE3EAE6)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Utility Services Vending',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textGrey),
                            ),
                            const SizedBox(height: 20),
                            GridView.count(
                              shrinkWrap: true,
                              clipBehavior: Clip.none,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisCount: 4,
                              crossAxisSpacing: 16,
                              mainAxisSpacing: 16,
                              childAspectRatio: 1.15,
                              children: [
                                Center(
                                  child: _FlareServiceIconItem(
                                    icon: LucideIcons.lock,
                                    label: context.tr('svc_budgeting'),
                                    color: const Color(0xFF10B981),
                                    customIconUrl: walletProvider.serviceIconUrl('budgeting'),
                                    seedOffset: 3,
                                    onTap: () => context
                                        .findAncestorStateOfType<MainNavigationHolderState>()
                                        ?.onTabSelected(1),
                                  ),
                                ),
                                Center(
                                  child: _FlareServiceIconItem(
                                    icon: LucideIcons.layers,
                                    label: context.tr('svc_bulk_sub'),
                                    color: const Color(0xFF14B8A6),
                                    customIconUrl: walletProvider.serviceIconUrl('bulk_sub'),
                                    seedOffset: 4,
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const BulkDisburserScreen(),
                                      ),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.smartphone,
                                    label: context.tr('svc_airtime'),
                                    color: const Color(0xFF22C55E),
                                    customIconUrl: walletProvider.serviceIconUrl('airtime'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(builder: (_) => const AirtimeDataScreen(isData: false)),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.barChart2,
                                    label: context.tr('svc_data'),
                                    color: const Color(0xFF4285F4),
                                    customIconUrl: walletProvider.serviceIconUrl('data'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(builder: (_) => const AirtimeDataScreen(isData: true)),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.zap,
                                    label: context.tr('svc_electricity'),
                                    color: const Color(0xFFF4B400),
                                    customIconUrl: walletProvider.serviceIconUrl('electricity'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(builder: (_) => const ElectricityScreen()),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.tv,
                                    label: context.tr('svc_cable'),
                                    color: const Color(0xFFEF4444),
                                    customIconUrl: walletProvider.serviceIconUrl('cable_tv'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(builder: (_) => const CableTvScreen()),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.gamepad2,
                                    label: context.tr('svc_betting'),
                                    color: const Color(0xFFA855F7),
                                    customIconUrl: walletProvider.serviceIconUrl('betting'),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(builder: (_) => const BettingScreen()),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: _buildCircularActionItem(
                                    context,
                                    icon: LucideIcons.graduationCap,
                                    label: context.tr('svc_academic'),
                                    color: const Color(0xFFF97316),
                                    customIconUrl: walletProvider.serviceIconUrl('academic'),
                                    onTap: () => _showAcademicPickerModal(context),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                // Right Column (flex: 2)
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Banners Slider
                      Text(
                        context.tr('campaigns_updates'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textGrey),
                      ),
                      const SizedBox(height: 12),
                      _buildMarketingSlider(context, walletProvider),
                      const SizedBox(height: 24),
                      // Transactions Card
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF161920) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: isDark ? const Color(0xFF262B36) : const Color(0xFFE3EAE6)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr('transactions'),
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textGrey),
                                ),
                                GestureDetector(
                                  onTap: () {
                                    context.findAncestorStateOfType<MainNavigationHolderState>()?.onTabSelected(3);
                                  },
                                  child: Text(
                                    context.tr('view_all'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            if (walletProvider.transactions.isEmpty)
                              const Center(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(vertical: 32.0),
                                  child: Text('No transactions yet.', style: TextStyle(color: AppColors.textGrey, fontSize: 13)),
                                ),
                              )
                            else
                              ListView.separated(
                                shrinkWrap: true,
                                padding: EdgeInsets.zero,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: walletProvider.transactions.length > 5 ? 5 : walletProvider.transactions.length,
                                separatorBuilder: (_, __) => const Divider(height: 20, thickness: 1, color: Colors.white10),
                                itemBuilder: (context, index) {
                                  final tx = walletProvider.transactions[index];
                                  return _buildTransactionItem(context, tx);
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopVirtualAccountCard({
    required String bankName,
    required String accountNumber,
    required bool isVerified,
    required TextTheme textTheme,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            bankName,
            style: const TextStyle(color: AppColors.accentLime, fontSize: 9, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 6),
          Text(
            accountNumber,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 4),
          Text(
            isVerified ? 'Active & Funded' : 'Action Required',
            style: TextStyle(color: isVerified ? Colors.white54 : Colors.orangeAccent, fontSize: 10),
          ),
        ],
      ),
    );
  }

  void _handleBannerTap(
    BuildContext context,
    Map<String, dynamic> banner,
    WalletProvider walletProvider,
  ) {
    final rawPayload = banner['action_payload'];
    AppActionRouter.navigate(
      context,
      actionType: banner['action_type']?.toString(),
      actionUrl: banner['action_url']?.toString(),
      actionPayload: rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : null,
      onCashbackTap: () => _openCashbackModal(context, walletProvider),
    );
  }
}

/// Service icon tile with a `NEW` badge and a lightweight sweeping outline flare
/// that plays at randomized intervals so new services stand out without distracting.
class _FlareServiceIconItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final int seedOffset;
  final String? customIconUrl;

  const _FlareServiceIconItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.seedOffset = 0,
    this.customIconUrl,
  });

  @override
  State<_FlareServiceIconItem> createState() => _FlareServiceIconItemState();
}

class _FlareServiceIconItemState extends State<_FlareServiceIconItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final math.Random _random;
  Timer? _nextFlareTimer;

  @override
  void initState() {
    super.initState();
    _random = math.Random(DateTime.now().microsecondsSinceEpoch ^ (widget.seedOffset * 7919));
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          _scheduleNextFlare();
        }
      });

    // Stagger initial flare so Budgeting & Bulk Sub don't fire in lockstep
    final initialDelayMs = 600 + _random.nextInt(1900) + (widget.seedOffset * 450);
    _nextFlareTimer = Timer(Duration(milliseconds: initialDelayMs), () {
      if (mounted) _controller.forward(from: 0);
    });
  }

  void _scheduleNextFlare() {
    _nextFlareTimer?.cancel();
    final delayMs = 2800 + _random.nextInt(4600);
    _nextFlareTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) _controller.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _nextFlareTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: widget.onTap,
      child: SizedBox(
        width: 72,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      return CustomPaint(
                        painter: _OutlineFlarePainter(
                          progress: _controller.value,
                          baseColor: widget.color,
                          flareColor: AppColors.accentLime,
                        ),
                        child: child,
                      );
                    },
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.color.withValues(alpha: isDark ? 0.08 : 0.06),
                        border: Border.all(color: widget.color, width: 1.5),
                      ),
                      child: (widget.customIconUrl != null && widget.customIconUrl!.isNotEmpty)
                          ? ClipOval(
                              child: Image.network(
                                widget.customIconUrl!,
                                width: 45,
                                height: 45,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) => Center(
                                  child: Icon(widget.icon, color: widget.color, size: 20),
                                ),
                              ),
                            )
                          : Center(
                              child: Icon(widget.icon, color: widget.color, size: 20),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark ? const Color(0xFFF0F4F2) : AppColors.textDark,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            Positioned(
              top: -6,
              right: 2,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final pulse = math.sin(_controller.value * math.pi).clamp(0.0, 1.0);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.accentLime,
                      borderRadius: BorderRadius.circular(6),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.accentLime.withValues(alpha: 0.35 + (pulse * 0.45)),
                          blurRadius: 4 + (pulse * 6),
                          spreadRadius: pulse * 1.2,
                        ),
                      ],
                    ),
                    child: child,
                  );
                },
                child: Text(
                  context.tr('new_badge'),
                  style: const TextStyle(
                    fontSize: 7,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF003D26),
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutlineFlarePainter extends CustomPainter {
  final double progress;
  final Color baseColor;
  final Color flareColor;

  const _OutlineFlarePainter({
    required this.progress,
    required this.baseColor,
    required this.flareColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || progress >= 1.0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 0.75;
    final envelope = math.sin(progress * math.pi).clamp(0.0, 1.0);

    // Subtle expanding outer halo
    final haloPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 + (envelope * 2.0)
      ..color = flareColor.withValues(alpha: 0.28 * envelope)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(center, radius + (progress * 4.5), haloPaint);

    // Sweeping luminous arc travelling around the circular outline
    final startAngle = -math.pi / 2 + (progress * math.pi * 2.4);
    const sweepAngle = math.pi * 0.75;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: [
          flareColor.withValues(alpha: 0.0),
          flareColor.withValues(alpha: 0.9 * envelope),
          Colors.white.withValues(alpha: 0.95 * envelope),
          baseColor.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.22, 0.33, 0.375],
        transform: GradientRotation(startAngle),
      ).createShader(rect);

    canvas.drawArc(rect, startAngle, sweepAngle, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _OutlineFlarePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.flareColor != flareColor;
  }
}
