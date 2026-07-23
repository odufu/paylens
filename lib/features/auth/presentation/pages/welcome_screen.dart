import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/features/auth/presentation/pages/sign_in_screen.dart';
import 'package:mspay/features/auth/presentation/pages/sign_up_screen.dart';
import 'package:mspay/core/utils/security_utils.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    // Run cyber security integrity audit
    final isSecured = SecurityUtils.verifyDeviceIntegrity();

    if (!isSecured) {
      return Scaffold(
        backgroundColor: const Color(0xFF0C1013),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.security,
                  color: Colors.redAccent,
                  size: 80,
                ),
                const SizedBox(height: 24),
                Text(
                  'Security Violation',
                  style: textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Pay Lenses cannot run on compromised, rooted, or jailbroken devices to protect your wallet and financial assets.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey.shade400,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          // Background Gradient Decoration
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.primaryForest,
                  Color(0xFF021B11),
                ],
              ),
            ),
          ),

          // Subtle background decorative circles for a premium organic feel
          Positioned(
            top: -100,
            right: -100,
            child: CircleAvatar(
              radius: 160,
              backgroundColor: Colors.white.withValues(alpha: 0.04),
            ),
          ),
          Positioned(
            bottom: -60,
            left: -80,
            child: CircleAvatar(
              radius: 140,
              backgroundColor: AppColors.accentLime.withValues(alpha: 0.03),
            ),
          ),

          // Responsive Content Layout - Overflow Free
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 32.0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 16),

                      // Animated App Logo
                      Center(
                        child: AnimatedLogoBorder(
                          child: const FintechWalletLensLogo(
                            size: 96,
                            isAnimating: true,
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),

                      // Brand Name & Subtitle
                      Text(
                        'PAY LENSES',
                        textAlign: TextAlign.center,
                        style: textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3.0,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Experience premium mobile wealth management and automated utilities. Settle bills instantly via Paystack and VTPass.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.8),
                          height: 1.5,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 48),

                      // Action Buttons
                      SizedBox(
                        height: 54,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const SignInScreen()),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accentLime,
                            foregroundColor: AppColors.textDark,
                            elevation: 4,
                            shadowColor: Colors.black26,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'Log In to Account',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      SizedBox(
                        height: 54,
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const SignUpScreen()),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white30, width: 1.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'Create New Account',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),

                      if (kIsWeb) ...[
                        const SizedBox(height: 20),
                        Center(
                          child: TextButton.icon(
                            onPressed: () async {
                              final url = Uri.parse('PayLense.apk');
                              if (await canLaunchUrl(url)) {
                                await launchUrl(
                                  url,
                                  mode: LaunchMode.externalApplication,
                                );
                              } else {
                                await launchUrl(url);
                              }
                            },
                            icon: const Icon(
                              Icons.android,
                              color: AppColors.accentLime,
                              size: 20,
                            ),
                            label: const Text(
                              'Download Android App (APK)',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
