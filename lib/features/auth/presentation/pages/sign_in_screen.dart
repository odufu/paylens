import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/api_constants.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/presentation/pages/forgot_password_screen.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/core/services/network_status_provider.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin(AuthProvider authProvider) async {
    if (!_formKey.currentState!.validate()) return;

    final isOnline = Provider.of<NetworkStatusProvider>(context, listen: false).isOnline;
    if (!isOnline) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('No Internet Connection'),
          content: const Text('Please check your network settings and try again.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    try {
      BrandedLoadingOverlay.show(context, message: 'Logging in...');
      await authProvider.signIn(
        phone: PhoneUtils.normalize(_phoneController.text),
        password: _passwordController.text.trim(),
      );
      BrandedLoadingOverlay.dismiss();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Logged in successfully!'),
            backgroundColor: AppColors.successGreen,
          ),
        );
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      BrandedLoadingOverlay.dismiss();
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Login Failed'),
            content: Text(e.toString().replaceAll('Exception: ', '')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    }
  }

  Future<void> _handleGoogleSignIn(AuthProvider authProvider) async {
    final isOnline = Provider.of<NetworkStatusProvider>(context, listen: false).isOnline;
    if (!isOnline) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('No Internet Connection'),
          content: const Text('Please check your network settings and try again.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    try {
      BrandedLoadingOverlay.show(context, message: 'Authenticating with Google...');
      await authProvider.signInWithGoogle();
      BrandedLoadingOverlay.dismiss();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Logged in with Google!'),
            backgroundColor: AppColors.successGreen,
          ),
        );
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      BrandedLoadingOverlay.dismiss();
      if (mounted) {
        final errMessage = e.toString().replaceAll('Exception: ', '');
        if (!errMessage.contains('cancelled')) {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Text('Authentication Failed'),
              content: Text(errMessage),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textTheme = Theme.of(context).textTheme;
    final screenWidth = MediaQuery.of(context).size.width;
    final isWideScreen = screenWidth >= 850;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D1114) : const Color(0xFFF4F6F8),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: isDark ? Colors.white : AppColors.textDark,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isWideScreen ? 940 : 480,
              ),
              child: isWideScreen
                  ? Card(
                      elevation: 8,
                      shadowColor: Colors.black26,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      color: isDark ? const Color(0xFF141A1E) : Colors.white,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Row(
                          children: [
                            // Left Column: Brand Hero
                            Expanded(
                              flex: 5,
                              child: Container(
                                padding: const EdgeInsets.all(40),
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      AppColors.primaryForest,
                                      Color(0xFF0F382A),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: AppColors.accentLime.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: const Icon(
                                        LucideIcons.shieldCheck,
                                        color: AppColors.accentLime,
                                        size: 36,
                                      ),
                                    ),
                                    const SizedBox(height: 24),
                                    const Text(
                                      'PayLenze',
                                      style: TextStyle(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Borderless Financial Intelligence & Automated Utility Vending Platform.',
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: Colors.white70,
                                        height: 1.5,
                                      ),
                                    ),
                                    const SizedBox(height: 36),
                                    _buildFeatureItem(
                                      icon: LucideIcons.zap,
                                      title: 'Instant Utility Vending',
                                      subtitle: 'Airtime, Data, Electricity & Cable TV',
                                    ),
                                    const SizedBox(height: 16),
                                    _buildFeatureItem(
                                      icon: LucideIcons.lock,
                                      title: 'Bank-Grade Infrastructure',
                                      subtitle: 'Atomic Ledger & End-to-End Encryption',
                                    ),
                                    const SizedBox(height: 16),
                                    _buildFeatureItem(
                                      icon: LucideIcons.coins,
                                      title: 'High-Yield Cashback',
                                      subtitle: 'Earn Cashback on every transaction',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // Right Column: Form Container
                            Expanded(
                              flex: 6,
                              child: Padding(
                                padding: const EdgeInsets.all(40.0),
                                child: _buildForm(context, authProvider, textTheme, isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Card(
                      elevation: 4,
                      shadowColor: Colors.black12,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      color: isDark ? const Color(0xFF141A1E) : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(28.0),
                        child: _buildForm(context, authProvider, textTheme, isDark),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureItem({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      children: [
        Icon(icon, color: AppColors.accentLime, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildForm(
    BuildContext context,
    AuthProvider authProvider,
    TextTheme textTheme,
    bool isDark,
  ) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('resume_session'),
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : AppColors.primaryForest,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Log in to access your digital wallet and utilities.',
            style: textTheme.bodyMedium?.copyWith(
              color: isDark ? Colors.white70 : AppColors.textDark.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 28),

          // Mobile Phone Number Input
          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: InputDecoration(
              labelText: context.tr('phone_number'),
              hintText: '08012345678 or +2348012345678',
              prefixIcon: const Icon(LucideIcons.phone, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            validator: PhoneUtils.validate,
          ),
          const SizedBox(height: 18),

          // Password Input
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: context.tr('password_label'),
              hintText: context.tr('password_label'),
              prefixIcon: const Icon(LucideIcons.lock, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? LucideIcons.eyeOff : LucideIcons.eye,
                  size: 18,
                ),
                onPressed: () {
                  setState(() {
                    _obscurePassword = !_obscurePassword;
                  });
                },
              ),
            ),
            validator: (val) {
              if (val == null || val.isEmpty || val.length < 6) {
                return 'Password must be at least 6 characters';
              }
              return null;
            },
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: authProvider.isLoading
                  ? null
                  : () {
                      if (ApiConstants.enableSmsOtp) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ForgotPasswordScreen(
                              initialPhone: _phoneController.text.trim(),
                            ),
                          ),
                        );
                      } else {
                        showDialog(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            title: const Text(
                              'Password Recovery',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            content: const Text(
                              'Automated SMS password reset is coming shortly. In the meantime, please contact PayLenze Support to verify your account and reset your password.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: const Text('OK'),
                              ),
                            ],
                          ),
                        );
                      }
                    },
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                context.tr('forgot_password'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),

          // Submit Login Button
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: authProvider.isLoading ? null : () => _handleLogin(authProvider),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 2,
              ),
              child: authProvider.isLoading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2.5,
                      ),
                    )
                  : Text(
                      context.tr('sign_in'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
            ),
          ),
          if (ApiConstants.enableGoogleSignIn) ...[
            const SizedBox(height: 20),

            // Divider
            Row(
              children: [
                Expanded(child: Divider(color: isDark ? Colors.white12 : Colors.grey.shade300)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'OR',
                    style: TextStyle(
                      color: isDark ? Colors.white70 : AppColors.textGrey,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                Expanded(child: Divider(color: isDark ? Colors.white12 : Colors.grey.shade300)),
              ],
            ),
            const SizedBox(height: 20),

            // Google Sign-In Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: OutlinedButton.icon(
                onPressed: authProvider.isLoading ? null : () => _handleGoogleSignIn(authProvider),
                icon: Icon(
                  LucideIcons.globe,
                  size: 20,
                  color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                ),
                label: Text(
                  'Continue with Google',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                    width: 1.5,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
