import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/theme/app_theme.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/di/injection_container.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/chatbot/presentation/state/chat_provider.dart';
import 'package:mspay/core/theme/theme_provider.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/features/auth/presentation/pages/welcome_screen.dart';
import 'package:mspay/features/dashboard/presentation/pages/main_navigation_holder.dart';
import 'package:mspay/features/profile/presentation/pages/admin_console_screen.dart';
import 'package:mspay/features/profile/presentation/pages/support_console_screen.dart';
import 'package:mspay/features/notifications/presentation/state/notification_provider.dart';
import 'package:mspay/core/services/network_status_provider.dart';
import 'package:mspay/core/services/package_catalog_service.dart';
import 'package:mspay/core/services/pricing_service.dart';
import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/core/presentation/widgets/network_status_banner.dart';
import 'package:mspay/features/auth/presentation/pages/resume_session_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await SupabaseService.initialize();
    await initGlobalDI();
    // Kick off non-blocking parallel warm-up so first frame renders immediately.
    unawaited(
      Future.wait([
        ProviderRouterService.init(),
        PricingService.init(),
        PackageCatalogService.init(),
      ]),
    );
  } catch (e) {
    debugPrint('Supabase failed to initialize: $e');
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => sl<AuthProvider>()),
        ChangeNotifierProvider(create: (_) => WalletProvider()),
        ChangeNotifierProvider(create: (_) => sl<ChatProvider>()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => NetworkStatusProvider()),
      ],
      child: const PayLenzeApp(),
    ),
  );
}

class PayLenzeApp extends StatelessWidget {
  static final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

  const PayLenzeApp({super.key});

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final themeProvider = Provider.of<ThemeProvider>(context);

    Widget homeWidget;
    if (authProvider.isSessionLocked) {
      homeWidget = const ResumeSessionScreen();
    } else if (!authProvider.isAuthenticated) {
      homeWidget = const WelcomeScreen();
    } else if (authProvider.isAdmin) {
      homeWidget = const AdminConsoleScreen(isRootHome: true);
    } else if (authProvider.isSupport) {
      homeWidget = const SupportConsoleScreen(isRootHome: true);
    } else {
      homeWidget = const MainNavigationHolder();
    }

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'PayLenze',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeProvider.themeMode,
      home: homeWidget,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        return Stack(
          children: [
            ?child,
            const Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: NetworkStatusBanner(),
            ),
          ],
        );
      },
    );
  }
}
