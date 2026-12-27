import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';

class ForgotPasswordScreen extends StatefulWidget {
  final String? initialPhone;

  const ForgotPasswordScreen({super.key, this.initialPhone});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

enum _ResetStep { enterPhone, enterOtp, enterNewPassword }

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _phoneFormKey = GlobalKey<FormState>();
  final _otpFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();

  late final TextEditingController _phoneController;
  final TextEditingController _otpController = TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController = TextEditingController();

  _ResetStep _step = _ResetStep.enterPhone;
  String _normalizedPhone = '';
  String _resetToken = '';
  bool _isBusy = false;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _errorMessage;
  String? _infoMessage;

  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;

  @override
  void initState() {
    super.initState();
    _phoneController = TextEditingController(text: widget.initialPhone ?? '');
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _phoneController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    if (seconds <= 0) return;
    setState(() => _cooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _sendCode({bool isResend = false}) async {
    if (!isResend && !_phoneFormKey.currentState!.validate()) return;
    if (_cooldownSeconds > 0 || _isBusy) return;

    final phone = isResend
        ? _normalizedPhone
        : PhoneUtils.normalize(_phoneController.text.trim());

    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final res = await authProvider.sendPasswordResetOtp(phone);
      final cooldown = (res['retry_after_seconds'] as num?)?.toInt() ?? 60;
      if (!mounted) return;
      setState(() {
        _normalizedPhone = phone;
        _step = _ResetStep.enterOtp;
        _otpController.clear();
        _infoMessage = res['message']?.toString() ??
            'If an account exists for this number, a 6-digit code has been sent.';
      });
      _startCooldown(cooldown);
    } on SmsOtpException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
      if (e.retryAfterSeconds != null && e.retryAfterSeconds! > 0) {
        _startCooldown(e.retryAfterSeconds!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _verifyCode() async {
    if (!_otpFormKey.currentState!.validate() || _isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final res = await authProvider.verifyPasswordResetOtp(
        phone: _normalizedPhone,
        code: _otpController.text.trim(),
      );
      final token = res['reset_token']?.toString() ?? '';
      if (token.isEmpty) {
        throw Exception('Verification succeeded, but no reset session was returned.');
      }
      if (!mounted) return;
      setState(() {
        _resetToken = token;
        _step = _ResetStep.enterNewPassword;
        _infoMessage = 'Phone verified. Set your new password below.';
      });
    } on SmsOtpException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _resetPassword() async {
    if (!_passwordFormKey.currentState!.validate() || _isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      await authProvider.completePasswordReset(
        phone: _normalizedPhone,
        resetToken: _resetToken,
        newPassword: _newPasswordController.text,
      );
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          icon: const Icon(
            LucideIcons.checkCircle2,
            color: AppColors.successGreen,
            size: 44,
          ),
          title: const Text(
            'Password Updated',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: const Text(
            'Your password has been reset successfully. Log in with your new password.',
            textAlign: TextAlign.center,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                Navigator.of(context).pop();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
              ),
              child: const Text('Back to Log In'),
            ),
          ],
        ),
      );
    } on SmsOtpException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stepNumber = _step.index + 1;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D1114) : const Color(0xFFF4F6F8),
      appBar: AppBar(
        title: Text(context.tr('forgot_password_title'), style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                elevation: 4,
                shadowColor: Colors.black12,
                color: isDark ? const Color(0xFF141A1E) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Progress indicator
                      Row(
                        children: List.generate(3, (idx) {
                          final active = idx < stepNumber;
                          return Expanded(
                            child: Container(
                              margin: EdgeInsets.only(right: idx < 2 ? 8 : 0),
                              height: 4,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                color: active
                                    ? (isDark ? AppColors.accentLime : AppColors.primaryForest)
                                    : (isDark ? Colors.white12 : Colors.grey.shade300),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Step $stepNumber of 3',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white60 : AppColors.textGrey,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _step == _ResetStep.enterPhone
                            ? 'Forgot Password?'
                            : _step == _ResetStep.enterOtp
                                ? 'Enter Verification Code'
                                : 'Choose New Password',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: isDark ? Colors.white : AppColors.primaryForest,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _step == _ResetStep.enterPhone
                            ? 'Enter your registered phone number and we will text you a 6-digit verification code.'
                            : _step == _ResetStep.enterOtp
                                ? 'Enter the 6-digit SMS code sent to $_normalizedPhone.'
                                : 'Use at least 8 characters with both letters and numbers.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: isDark ? Colors.white70 : AppColors.textGrey,
                        ),
                      ),
                      const SizedBox(height: 20),

                      if (_errorMessage != null) ...[
                        _StatusBanner(
                          text: _errorMessage!,
                          isError: true,
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (_infoMessage != null) ...[
                        _StatusBanner(
                          text: _infoMessage!,
                          isError: false,
                        ),
                        const SizedBox(height: 16),
                      ],

                      if (_step == _ResetStep.enterPhone) _buildPhoneStep(),
                      if (_step == _ResetStep.enterOtp) _buildOtpStep(),
                      if (_step == _ResetStep.enterNewPassword) _buildPasswordStep(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneStep() {
    return Form(
      key: _phoneFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: InputDecoration(
              labelText: 'Mobile Phone Number',
              hintText: '08012345678 or +2348012345678',
              prefixIcon: const Icon(LucideIcons.phone, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            validator: PhoneUtils.validate,
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _isBusy || _cooldownSeconds > 0 ? null : () => _sendCode(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isBusy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                    )
                  : Text(
                      _cooldownSeconds > 0
                          ? 'Wait ${_cooldownSeconds}s'
                          : 'Send Reset Code',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpStep() {
    return Form(
      key: _otpFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _otpController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: 8,
            ),
            decoration: InputDecoration(
              labelText: '6-Digit SMS Code',
              counterText: '',
              prefixIcon: const Icon(LucideIcons.messageSquareCode, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            validator: (v) {
              if (v == null || v.trim().length != 6) {
                return 'Enter the 6-digit code sent via SMS';
              }
              return null;
            },
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _isBusy ? null : _verifyCode,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isBusy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                    )
                  : const Text(
                      'Verify Code',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _isBusy
                    ? null
                    : () => setState(() {
                          _step = _ResetStep.enterPhone;
                          _errorMessage = null;
                          _infoMessage = null;
                        }),
                child: const Text('Change Number'),
              ),
              TextButton(
                onPressed: _isBusy || _cooldownSeconds > 0
                    ? null
                    : () => _sendCode(isResend: true),
                child: Text(
                  _cooldownSeconds > 0
                      ? 'Resend in ${_cooldownSeconds}s'
                      : 'Resend Code',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPasswordStep() {
    return Form(
      key: _passwordFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _newPasswordController,
            obscureText: _obscureNew,
            decoration: InputDecoration(
              labelText: 'New Password',
              prefixIcon: const Icon(LucideIcons.lock, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              suffixIcon: IconButton(
                icon: Icon(_obscureNew ? LucideIcons.eyeOff : LucideIcons.eye, size: 18),
                onPressed: () => setState(() => _obscureNew = !_obscureNew),
              ),
            ),
            validator: AuthProvider.validateNewPassword,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmPasswordController,
            obscureText: _obscureConfirm,
            decoration: InputDecoration(
              labelText: 'Confirm New Password',
              prefixIcon: const Icon(LucideIcons.shieldCheck, size: 20),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              suffixIcon: IconButton(
                icon: Icon(_obscureConfirm ? LucideIcons.eyeOff : LucideIcons.eye, size: 18),
                onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
            validator: (v) {
              if (v != _newPasswordController.text) {
                return 'Passwords do not match';
              }
              return null;
            },
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _isBusy ? null : _resetPassword,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isBusy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                    )
                  : const Text(
                      'Reset Password',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final String text;
  final bool isError;

  const _StatusBanner({required this.text, required this.isError});

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppColors.errorRed : AppColors.successGreen;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? LucideIcons.alertCircle : LucideIcons.checkCircle2,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
