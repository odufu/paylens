import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/api_constants.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/core/services/network_status_provider.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _referralController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _prefillReferralCode();
  }

  Future<void> _prefillReferralCode() async {
    try {
      final queryRef = (Uri.base.queryParameters['ref'] ?? '').trim().toUpperCase();
      if (queryRef.isNotEmpty) {
        _referralController.text = queryRef;
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final saved = (prefs.getString('pending_referral_code') ?? '').trim().toUpperCase();
      if (saved.isNotEmpty && mounted) {
        _referralController.text = saved;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _referralController.dispose();
    super.dispose();
  }

  Future<void> _handleSignup(AuthProvider authProvider) async {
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
      BrandedLoadingOverlay.show(context, message: 'Creating account...');
      final optionalEmail = _emailController.text.trim();
      await authProvider.signUp(
        phone: PhoneUtils.normalize(_phoneController.text),
        password: _passwordController.text.trim(),
        fullName: _nameController.text.trim(),
        email: optionalEmail.isNotEmpty ? optionalEmail : null,
      );

      final refCode = _referralController.text.trim().toUpperCase();
      if (refCode.isNotEmpty && SupabaseService.client.auth.currentUser != null) {
        try {
          final res = await SupabaseService.client.rpc('apply_referral_code', params: {'p_code': refCode});
          if (res is Map && res['success'] == true) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove('pending_referral_code');
          }
        } catch (e) {
          debugPrint('apply_referral_code skipped after signup: $e');
        }
      }

      BrandedLoadingOverlay.dismiss();
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) {
            final isDarkDialog = Theme.of(dialogContext).brightness == Brightness.dark;
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              icon: Icon(
                LucideIcons.checkCircle2,
                color: isDarkDialog ? AppColors.accentLime : AppColors.primaryForest,
                size: 48,
              ),
              title: const Text(
                'Account Created!',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              content: const Text(
                'Your PayLenze profile has been created with your mobile phone number. If phone verification is enabled on the backend, please verify your number via SMS. Otherwise, you can log in now.',
                textAlign: TextAlign.center,
              ),
              actionsAlignment: MainAxisAlignment.center,
              actions: [
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    Navigator.of(context).pop();
                  },
                  child: const Text('Back to Welcome'),
                ),
              ],
            );
          },
        );
      }
    } catch (e) {
      BrandedLoadingOverlay.dismiss();
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Registration Failed'),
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
            content: Text('Logging in with Google...'),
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
                                        LucideIcons.userPlus,
                                        color: AppColors.accentLime,
                                        size: 36,
                                      ),
                                    ),
                                    const SizedBox(height: 24),
                                    const Text(
                                      'Join PayLenze',
                                      style: TextStyle(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Experience next-generation financial services, instant utility vending, and smart cashback rewards.',
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: Colors.white70,
                                        height: 1.5,
                                      ),
                                    ),
                                    const SizedBox(height: 36),
                                    _buildFeatureItem(
                                      icon: LucideIcons.wallet,
                                      title: 'Smart Digital Wallet',
                                      subtitle: 'Dedicated virtual bank account funding',
                                    ),
                                    const SizedBox(height: 16),
                                    _buildFeatureItem(
                                      icon: LucideIcons.percent,
                                      title: 'Zero Hidden Fees',
                                      subtitle: 'Transparent pricing & commission splits',
                                    ),
                                    const SizedBox(height: 16),
                                    _buildFeatureItem(
                                      icon: LucideIcons.sparkles,
                                      title: 'Cashback Rewards',
                                      subtitle: 'Automated cashback pool distribution',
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
            context.tr('sign_up'),
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : AppColors.primaryForest,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Join PayLenze and start managing your wealth today.',
            style: textTheme.bodyMedium?.copyWith(
              color: isDark ? Colors.white70 : AppColors.textDark.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primaryForest, Color(0xFF0A3D2C)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.accentLime.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.gift, color: AppColors.accentLime, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('signup_welcome_bonus_title'),
                        style: const TextStyle(
                          color: AppColors.accentLime,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.tr('signup_welcome_bonus_sub'),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.2,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Full Name Input
          TextFormField(
            controller: _nameController,
            keyboardType: TextInputType.name,
            decoration: InputDecoration(
              labelText: context.tr('full_name'),
              hintText: 'e.g. Darlington Nnamdi',
              prefixIcon: const Icon(LucideIcons.user, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            validator: (val) {
              if (val == null || val.trim().isEmpty || val.trim().split(' ').length < 2) {
                return 'Please enter your full first and last name';
              }
              return null;
            },
          ),
          const SizedBox(height: 18),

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

          // Optional Email Input (for Paystack receipts / dedicated accounts)
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              labelText: context.tr('email_address'),
              hintText: 'user@domain.com',
              helperText: 'Optional — used for Paystack receipts & virtual account',
              prefixIcon: const Icon(LucideIcons.mail, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            validator: (val) {
              if (val == null || val.trim().isEmpty) return null;
              final trimmed = val.trim();
              if (!trimmed.contains('@') || !trimmed.contains('.')) {
                return 'Please enter a valid email address';
              }
              return null;
            },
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
          const SizedBox(height: 18),

          // Optional Referral Code Input
          TextFormField(
            controller: _referralController,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: context.tr('signup_ref_code_label'),
              hintText: 'e.g. PL8K4M2P',
              helperText: context.tr('signup_ref_code_helper'),
              prefixIcon: const Icon(LucideIcons.gift, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 28),

          // Submit Signup Button
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: authProvider.isLoading ? null : () => _handleSignup(authProvider),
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
                      context.tr('sign_up'),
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
