import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/features/auth/presentation/pages/kyc_verification_screen.dart';
import 'package:mspay/features/notifications/presentation/pages/notification_screen.dart';
import 'package:mspay/features/profile/presentation/pages/profile_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/airtime_data_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/betting_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/bulk_subscription_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/cable_tv_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/electricity_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/jamb_screen.dart';
import 'package:mspay/features/utilities/presentation/pages/waec_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/budget_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/fund_wallet_screen.dart';
import 'package:mspay/features/wallet/presentation/pages/transfer_screen.dart';

class AppActionOption {
  final String type;
  final String label;
  final String defaultCta;
  final String defaultPath;
  final IconData icon;

  const AppActionOption({
    required this.type,
    required this.label,
    required this.defaultCta,
    required this.defaultPath,
    required this.icon,
  });
}

/// Shared deep-link & pre-fill action router used by Notifications, live push overlays,
/// and Home marketing banners so every tap lands directly on the right PayLenze flow.
class AppActionRouter {
  static const List<AppActionOption> options = [
    AppActionOption(
      type: 'none',
      label: 'No Action (View Only)',
      defaultCta: '',
      defaultPath: '',
      icon: LucideIcons.ban,
    ),
    AppActionOption(
      type: 'data',
      label: 'Buy Data Bundle',
      defaultCta: 'Buy Data Now',
      defaultPath: '/data',
      icon: LucideIcons.wifi,
    ),
    AppActionOption(
      type: 'airtime',
      label: 'Buy Airtime',
      defaultCta: 'Recharge Airtime',
      defaultPath: '/airtime',
      icon: LucideIcons.smartphone,
    ),
    AppActionOption(
      type: 'electricity',
      label: 'Pay Electricity Bill',
      defaultCta: 'Pay Power Bill',
      defaultPath: '/electricity',
      icon: LucideIcons.zap,
    ),
    AppActionOption(
      type: 'cable',
      label: 'Renew Cable TV',
      defaultCta: 'Renew Cable TV',
      defaultPath: '/cable',
      icon: LucideIcons.tv,
    ),
    AppActionOption(
      type: 'betting',
      label: 'Fund Betting Wallet',
      defaultCta: 'Top Up Betting',
      defaultPath: '/betting',
      icon: LucideIcons.gamepad2,
    ),
    AppActionOption(
      type: 'waec',
      label: 'Buy WAEC e-PIN',
      defaultCta: 'Buy WAEC PIN',
      defaultPath: '/waec',
      icon: LucideIcons.graduationCap,
    ),
    AppActionOption(
      type: 'jamb',
      label: 'Buy JAMB e-PIN',
      defaultCta: 'Buy JAMB PIN',
      defaultPath: '/jamb',
      icon: LucideIcons.bookOpen,
    ),
    AppActionOption(
      type: 'budget',
      label: 'Smart Budgeting',
      defaultCta: 'Open Budgeting',
      defaultPath: '/budgeting',
      icon: LucideIcons.lock,
    ),
    AppActionOption(
      type: 'bulk_sub',
      label: 'Bulk Subscriptions',
      defaultCta: 'Open Bulk Sub',
      defaultPath: '/bulk-sub',
      icon: LucideIcons.layers,
    ),
    AppActionOption(
      type: 'transfer',
      label: 'Wallet Transfer (Phone ID)',
      defaultCta: 'Send Money',
      defaultPath: '/transfers',
      icon: LucideIcons.arrowLeftRight,
    ),
    AppActionOption(
      type: 'fund_wallet',
      label: 'Fund Wallet',
      defaultCta: 'Fund Wallet',
      defaultPath: '/fund-wallet',
      icon: LucideIcons.wallet,
    ),
    AppActionOption(
      type: 'kyc',
      label: 'Upgrade to Tier 2 (BVN KYC)',
      defaultCta: 'Upgrade to Tier 2',
      defaultPath: '/kyc',
      icon: LucideIcons.shieldCheck,
    ),
    AppActionOption(
      type: 'cashback',
      label: 'Cashback Rewards',
      defaultCta: 'View Cashback',
      defaultPath: '/loyalty',
      icon: LucideIcons.sparkles,
    ),
    AppActionOption(
      type: 'profile',
      label: 'Profile & Account',
      defaultCta: 'Open Profile',
      defaultPath: '/profile',
      icon: LucideIcons.user,
    ),
    AppActionOption(
      type: 'notifications',
      label: 'Notifications Center',
      defaultCta: 'View Notifications',
      defaultPath: '/notifications',
      icon: LucideIcons.bell,
    ),
  ];

  static AppActionOption optionFor(String? type) {
    final norm = (type ?? 'none').trim().toLowerCase();
    return options.firstWhere(
      (o) => o.type == norm,
      orElse: () => options.first,
    );
  }

  static String? inferTypeFromPath(String? actionUrl) {
    final p = (actionUrl ?? '').trim().toLowerCase();
    if (p.isEmpty) return null;
    if (p.startsWith('/data')) return 'data';
    if (p.startsWith('/airtime')) return 'airtime';
    if (p.startsWith('/electricity') || p.startsWith('/power')) return 'electricity';
    if (p.startsWith('/cable') || p.startsWith('/tv')) return 'cable';
    if (p.startsWith('/betting')) return 'betting';
    if (p.startsWith('/waec')) return 'waec';
    if (p.startsWith('/jamb')) return 'jamb';
    if (p.startsWith('/bulk')) return 'bulk_sub';
    if (p.startsWith('/budget')) return 'budget';
    if (p.startsWith('/transfer')) return 'transfer';
    if (p.startsWith('/fund')) return 'fund_wallet';
    if (p.startsWith('/kyc') || p.startsWith('/verify')) return 'kyc';
    if (p.startsWith('/loyalty') || p.startsWith('/cashback') || p.startsWith('/redeem')) return 'cashback';
    if (p.startsWith('/profile')) return 'profile';
    if (p.startsWith('/notif')) return 'notifications';
    return null;
  }

  static String describeAction({
    String? actionType,
    String? actionUrl,
    Map<String, dynamic>? actionPayload,
  }) {
    final resolvedType = (actionType != null && actionType.trim().isNotEmpty && actionType != 'none')
        ? actionType.trim().toLowerCase()
        : inferTypeFromPath(actionUrl);
    if (resolvedType == null || resolvedType == 'none') return 'No tap action';
    final base = optionFor(resolvedType).label;
    final payload = actionPayload ?? const {};
    final extras = <String>[];
    final provider = (payload['provider'] ?? '').toString().trim();
    final pkgName = (payload['package_name'] ?? '').toString().trim();
    final amount = payload['amount'];
    if (provider.isNotEmpty) extras.add(provider.toUpperCase());
    if (pkgName.isNotEmpty) extras.add(pkgName);
    if (amount is num && amount > 0) extras.add('₦${amount.toStringAsFixed(0)}');
    if (extras.isEmpty) return base;
    return '$base (${extras.join(' • ')})';
  }

  static bool hasAction({
    String? actionType,
    String? actionUrl,
  }) {
    final t = (actionType != null && actionType.trim().isNotEmpty)
        ? actionType.trim().toLowerCase()
        : (inferTypeFromPath(actionUrl) ?? 'none');
    return t != 'none' && t.isNotEmpty;
  }

  static Future<void> navigate(
    BuildContext context, {
    String? actionType,
    String? actionUrl,
    Map<String, dynamic>? actionPayload,
    VoidCallback? onCashbackTap,
  }) async {
    final resolvedType = (actionType != null && actionType.trim().isNotEmpty && actionType != 'none')
        ? actionType.trim().toLowerCase()
        : inferTypeFromPath(actionUrl);
    if (resolvedType == null || resolvedType == 'none') return;

    final p = actionPayload ?? const <String, dynamic>{};
    final provider = (p['provider'] ?? '').toString().trim();
    final pkgCode = (p['package_code'] ?? '').toString().trim();
    final phone = (p['phone'] ?? '').toString().trim();
    final rawAmt = p['amount'];
    final double? amount = rawAmt is num ? rawAmt.toDouble() : double.tryParse('$rawAmt');

    Widget? destination;
    switch (resolvedType) {
      case 'data':
        destination = AirtimeDataScreen(
          isData: true,
          initialProvider: provider.isEmpty ? null : provider,
          initialPackageId: pkgCode.isEmpty ? null : pkgCode,
          initialPhone: phone.isEmpty ? null : phone,
        );
        break;
      case 'airtime':
        destination = AirtimeDataScreen(
          isData: false,
          initialProvider: provider.isEmpty ? null : provider,
          initialPhone: phone.isEmpty ? null : phone,
          initialAmount: (amount != null && amount > 0) ? amount : null,
        );
        break;
      case 'electricity':
        destination = const ElectricityScreen();
        break;
      case 'cable':
        destination = const CableTvScreen();
        break;
      case 'betting':
        destination = const BettingScreen();
        break;
      case 'waec':
        destination = const WaecScreen();
        break;
      case 'jamb':
        destination = const JambScreen();
        break;
      case 'budget':
        destination = const BudgetScreen(isActive: true, autoStartTour: true);
        break;
      case 'bulk_sub':
        destination = const BulkSubscriptionScreen(autoStartTour: true);
        break;
      case 'transfer':
        destination = const TransferScreen();
        break;
      case 'fund_wallet':
        destination = const FundWalletScreen();
        break;
      case 'kyc':
        destination = const KycVerificationScreen();
        break;
      case 'cashback':
        if (onCashbackTap != null) {
          onCashbackTap();
          return;
        }
        destination = const ProfileScreen();
        break;
      case 'profile':
        destination = const ProfileScreen();
        break;
      case 'notifications':
        destination = const NotificationScreen();
        break;
    }

    if (destination != null && context.mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => destination!));
    }
  }
}
