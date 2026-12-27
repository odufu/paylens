import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/notifications/presentation/state/notification_provider.dart';

class KycVerificationScreen extends StatefulWidget {
  const KycVerificationScreen({super.key});

  @override
  State<KycVerificationScreen> createState() => _KycVerificationScreenState();
}

class _KycVerificationScreenState extends State<KycVerificationScreen> {
  int _currentStep = 0;
  final _formKey = GlobalKey<FormState>();
  
  final TextEditingController _bvnController = TextEditingController();
  final TextEditingController _dobController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _bvnController.dispose();
    _dobController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2000, 1, 1),
      firstDate: DateTime(1920),
      lastDate: DateTime.now().subtract(const Duration(days: 365 * 16)), // Minimum 16 years old
      builder: (context, child) {
        final isDarkPicker = Theme.of(context).brightness == Brightness.dark;
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: isDarkPicker
                ? const ColorScheme.dark(
                    primary: AppColors.accentLime,
                    onPrimary: Color(0xFF003824),
                    surface: Color(0xFF161920),
                    onSurface: Colors.white,
                  )
                : const ColorScheme.light(
                    primary: AppColors.primaryForest,
                    onPrimary: Colors.white,
                    onSurface: AppColors.textDark,
                  ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _dobController.text = "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
      });
    }
  }

  Future<void> _verifyIdentity(WalletProvider walletProvider) async {
    if (!_formKey.currentState!.validate()) return;
    
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final success = await walletProvider.verifyBvnAndProvisionWallet(
        bvn: _bvnController.text.trim(),
        dob: _dobController.text.trim(),
      );

      if (success) {
        if (mounted) {
          Provider.of<NotificationProvider>(context, listen: false).addNotification(
            context,
            title: 'Upgraded to Tier 2 (BVN Verified)',
            body: 'Your account has been upgraded to Tier 2. Special offers for Tier 2 holders are coming soon.',
            category: 'alerts',
          );
        }
        setState(() {
          _currentStep = 2; // Advance to success step
        });
      } else {
        setState(() {
          _errorMessage = 'Verification failed. Please check your BVN and Date of Birth details and try again.';
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      setState(() {
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletProvider = Provider.of<WalletProvider>(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('kyc_title'), style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: Container(
        color: isDark ? const Color(0xFF0C1013) : const Color(0xFFF8F9FA),
        child: Column(
          children: [
            // STEP INDICATOR HEADERS
            if (_currentStep < 2) _buildStepIndicators(isDark),
            
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: _currentStep == 0
                    ? _buildStep1Disclosure(textTheme, isDark)
                    : _currentStep == 1
                        ? _buildStep2Form(walletProvider, textTheme, isDark)
                        : _buildStep3Success(walletProvider, textTheme, isDark),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepIndicators(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 32),
      color: isDark ? const Color(0xFF131B18) : AppColors.primaryForest.withValues(alpha: 0.05),
      child: Row(
        children: [
          _buildStepNode(0, 'Disclosure', _currentStep >= 0, isDark),
          _buildStepConnector(_currentStep >= 1, isDark),
          _buildStepNode(1, 'Verify ID', _currentStep >= 1, isDark),
        ],
      ),
    );
  }

  Widget _buildStepNode(int index, String label, bool isActive, bool isDark) {
    final activeBg = isDark ? AppColors.accentLime : AppColors.primaryForest;
    final activeFg = isDark ? const Color(0xFF003824) : Colors.white;
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isActive ? activeBg : (isDark ? Colors.white24 : Colors.grey.shade400),
          ),
          alignment: Alignment.center,
          child: Text(
            '${index + 1}',
            style: TextStyle(
              color: isActive ? activeFg : Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            color: isActive
                ? activeBg
                : (isDark ? Colors.white54 : Colors.grey.shade600),
            fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  Widget _buildStepConnector(bool isActive, bool isDark) {
    return Expanded(
      child: Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 16),
        color: isActive
            ? (isDark ? AppColors.accentLime : AppColors.primaryForest)
            : (isDark ? Colors.white12 : Colors.grey.shade300),
      ),
    );
  }

  Widget _buildStep1Disclosure(TextTheme textTheme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('kyc_title'),
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          context.tr('kyc_subtitle'),
          style: textTheme.bodyMedium?.copyWith(
            color: isDark ? Colors.white70 : AppColors.textGrey,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 24),

        // NDPR / SECURITY CARD
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF13221C) : AppColors.primaryForest.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? AppColors.accentLime.withValues(alpha: 0.25)
                  : AppColors.primaryForest.withValues(alpha: 0.12),
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.shieldCheck,
                    color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Security Assurances',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildDisclosureBullet(
                icon: LucideIcons.lock,
                title: 'Fully Encrypted',
                subtitle: 'Your BVN data is sent securely using HTTPS to backend verification channels and is never saved locally.',
                isDark: isDark,
              ),
              const SizedBox(height: 12),
              _buildDisclosureBullet(
                icon: LucideIcons.ban,
                title: 'No Fund Access',
                subtitle: 'Entering your BVN does NOT give PayLenze access to your bank balance, account credentials, or funds.',
                isDark: isDark,
              ),
              const SizedBox(height: 12),
              _buildDisclosureBullet(
                icon: LucideIcons.checkCircle,
                title: 'Regulatory Compliance',
                subtitle: 'Strictly matching your BVN record details ensures compliance with Nigeria Anti-Money Laundering (AML) standards.',
                isDark: isDark,
              ),
            ],
          ),
        ),
        const SizedBox(height: 36),

        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: () {
              setState(() {
                _currentStep = 1;
              });
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryForest,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(context.tr('continue_btn'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(width: 8),
                const Icon(LucideIcons.arrowRight, size: 16),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDisclosureBullet({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isDark,
  }) {
    final accent = isDark ? AppColors.accentLime : AppColors.primaryForest;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent)),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? Colors.white70 : AppColors.textGrey,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep2Form(WalletProvider walletProvider, TextTheme textTheme, bool isDark) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Enter Credentials',
            style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Please input your details exactly as they appear on your official bank registration documents.',
            style: TextStyle(color: AppColors.textGrey, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 24),

          // BVN Input
          TextFormField(
            controller: _bvnController,
            keyboardType: TextInputType.number,
            maxLength: 11,
            decoration: InputDecoration(
              labelText: context.tr('bvn_label'),
              hintText: context.tr('bvn_hint'),
              prefixIcon: const Icon(LucideIcons.hash),
              counterText: '',
            ),
            validator: (val) {
              if (val == null || val.length != 11 || int.tryParse(val) == null) {
                return 'Please enter a valid 11-digit Bank Verification Number';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          // Date of Birth Input
          TextFormField(
            controller: _dobController,
            readOnly: true,
            onTap: () => _selectDate(context),
            decoration: InputDecoration(
              labelText: context.tr('dob_label'),
              hintText: 'YYYY-MM-DD',
              prefixIcon: const Icon(LucideIcons.calendar),
            ),
            validator: (val) {
              if (val == null || val.isEmpty) {
                return 'Please select your Date of Birth';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          // Phone Number Input
          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: context.tr('phone_number'),
              hintText: 'e.g. 08012345678',
              prefixIcon: const Icon(LucideIcons.phone),
            ),
            validator: (val) {
              if (val == null || val.trim().length < 10) {
                return 'Please enter a valid phone number';
              }
              return null;
            },
          ),
          
          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.errorRed.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.alertCircle, color: AppColors.errorRed, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(color: AppColors.errorRed, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 36),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _isSubmitting ? null : () => _verifyIdentity(walletProvider),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                    )
                  : Text(context.tr('verify_bvn_btn'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton(
              onPressed: _isSubmitting ? null : () => setState(() => _currentStep = 0),
              child: Text(
                'Back to assurances',
                style: TextStyle(
                  color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Success(WalletProvider walletProvider, TextTheme textTheme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.successGreen,
          ),
          child: const Icon(LucideIcons.check, color: Colors.white, size: 48),
        ),
        const SizedBox(height: 24),
        Text(
          context.tr('kyc_verified_title'),
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          context.tr('kyc_verified_sub'),
          style: TextStyle(
            color: isDark ? Colors.white70 : AppColors.textGrey,
            fontSize: 13,
            height: 1.4,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),

        // Accounts list cards
        _buildSuccessAccountCard(
          bankName: walletProvider.paystackBankName,
          accountNumber: walletProvider.paystackAccountNumber,
          isDark: isDark,
        ),
        const SizedBox(height: 12),
        _buildSuccessAccountCard(
          bankName: 'Titan Trust Bank',
          accountNumber: walletProvider.sterlingAccountNumber,
          isDark: isDark,
        ),
        const SizedBox(height: 48),

        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryForest,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(context.tr('done_btn'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ),
      ],
    );
  }

  Widget _buildSuccessAccountCard({
    required String bankName,
    required String accountNumber,
    required bool isDark,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade200,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                bankName.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white60 : AppColors.textGrey,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                accountNumber,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 1.0),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.successGreen.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'ACTIVE',
              style: TextStyle(color: AppColors.successGreen, fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
