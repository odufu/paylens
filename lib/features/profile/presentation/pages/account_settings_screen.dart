import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/api_constants.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  bool _isSavingName = false;

  @override
  void initState() {
    super.initState();
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    _nameController = TextEditingController(text: authProvider.userFullName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _saveProfileName() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSavingName = true;
    });

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      await authProvider.updateProfileName(_nameController.text.trim());

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile name updated successfully!'),
            backgroundColor: AppColors.successGreen,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update name: $e'),
            backgroundColor: AppColors.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingName = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('account_settings_title'), style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          color: Theme.of(context).cardColor,
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('personal_info'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? AppColors.accentLime
                          : AppColors.primaryForest,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: context.tr('full_name'),
                      prefixIcon: Icon(
                        LucideIcons.user,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppColors.accentLime
                            : AppColors.primaryForest,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? AppColors.accentLime
                              : AppColors.primaryForest,
                          width: 2,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter your full name';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _isSavingName ? null : _saveProfileName,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryForest,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: _isSavingName
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Text(
                              context.tr('save_changes'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            color: Theme.of(context).cardColor,
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Consumer<AuthProvider>(
                builder: (context, authProvider, child) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('security_section'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? AppColors.accentLime
                              : AppColors.primaryForest,
                        ),
                      ),
                      const SizedBox(height: 16),
                      
                      // Transaction PIN config
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          LucideIcons.lock,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? AppColors.accentLime
                              : AppColors.primaryForest,
                        ),
                        title: Text(context.tr('transaction_pin'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          authProvider.hasTransactionPin 
                              ? context.tr('change_tx_pin')
                              : context.tr('set_tx_pin'),
                          style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                        trailing: const Icon(LucideIcons.chevronRight, size: 18),
                        onTap: () => _showSetPinDialog(context, authProvider),
                      ),
                      const Divider(height: 24),

                      // Change Login Password
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          LucideIcons.keyRound,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? AppColors.accentLime
                              : AppColors.primaryForest,
                        ),
                        title: Text(context.tr('change_password'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          context.tr('update_password'),
                          style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                        trailing: const Icon(LucideIcons.chevronRight, size: 18),
                        onTap: () => _showChangePasswordDialog(context, authProvider),
                      ),
                      const Divider(height: 24),

                      if (ApiConstants.enableSmsOtp) ...[
                        // Phone SMS Verification
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            LucideIcons.smartphone,
                            color: authProvider.phoneVerified
                                ? AppColors.successGreen
                                : AppColors.primaryForest,
                          ),
                          title: Row(
                            children: [
                              const Text(
                                'Phone Verification',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                              if (authProvider.phoneVerified) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.successGreen.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Text(
                                    'Verified',
                                    style: TextStyle(
                                      color: AppColors.successGreen,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            authProvider.phoneVerified
                                ? (authProvider.userPhone.isNotEmpty
                                    ? '${authProvider.userPhone} verified via SMS.'
                                    : 'Phone number verified via SMS.')
                                : 'Verify your mobile number via 6-digit SMS code.',
                            style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                          ),
                          trailing: authProvider.phoneVerified
                              ? const Icon(LucideIcons.checkCircle2, size: 18, color: AppColors.successGreen)
                              : const Icon(LucideIcons.chevronRight, size: 18),
                          onTap: authProvider.phoneVerified
                              ? null
                              : () => _showPhoneVerifyDialog(context, authProvider),
                        ),
                        const Divider(height: 24),
                      ],

                      // Biometrics Toggle
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(
                          LucideIcons.fingerprint,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? AppColors.accentLime
                              : AppColors.primaryForest,
                        ),
                        title: Text(context.tr('biometric_auth'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                        subtitle: Text(context.tr('biometric_auth_sub'), style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
                        value: authProvider.biometricsEnabled,
                        activeColor: AppColors.successGreen,
                        onChanged: (val) async {
                          if (val) {
                            final success = await authProvider.authenticateWithBiometrics(
                              'Confirm identity to enable biometrics authentication',
                            );
                            if (success) {
                              await authProvider.setBiometricsEnabled(true);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Biometrics enabled successfully!'),
                                    backgroundColor: AppColors.successGreen,
                                  ),
                                );
                              }
                            }
                          } else {
                            await authProvider.setBiometricsEnabled(false);
                          }
                        },
                      ),
                    ],
                  );
                }
              ),
            ),
          ),
          const SizedBox(height: 20),
          // Danger Zone — Google Play Account Deletion requirement
          Card(
            elevation: 1,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: AppColors.errorRed.withValues(alpha: 0.3)),
            ),
            color: Theme.of(context).cardColor,
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Consumer<AuthProvider>(
                builder: (context, authProvider, _) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('danger_zone'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.errorRed,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(LucideIcons.trash2, color: AppColors.errorRed),
                        title: Text(
                          context.tr('delete_account'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.errorRed,
                          ),
                        ),
                        subtitle: const Text(
                          'Permanently delete your account and personal data.',
                          style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                        trailing: const Icon(LucideIcons.chevronRight, size: 18, color: AppColors.errorRed),
                        onTap: () => _showDeleteAccountDialog(context, authProvider),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          ],
        ),
      ),
    );
  }

  void _showSetPinDialog(BuildContext context, AuthProvider authProvider) {
    final pinController1 = TextEditingController();
    final pinController2 = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Theme.of(context).cardColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(LucideIcons.key, color: AppColors.primaryForest),
              const SizedBox(width: 8),
              Text(
                authProvider.hasTransactionPin ? 'Change PIN' : 'Set PIN',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: pinController1,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 4,
                    decoration: InputDecoration(
                      labelText: 'New 4-Digit PIN',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().length != 4 || int.tryParse(v) == null) {
                        return 'Enter a 4-digit numeric PIN';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: pinController2,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 4,
                    decoration: InputDecoration(
                      labelText: 'Confirm New PIN',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    validator: (v) {
                      if (v != pinController1.text) {
                        return 'PINs do not match';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel', style: TextStyle(color: AppColors.textGrey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () async {
                if (formKey.currentState!.validate()) {
                  final success = await authProvider.setTransactionPin(pinController1.text.trim());
                  if (context.mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          success 
                              ? 'Transaction PIN saved successfully!' 
                              : 'Failed to save transaction PIN.',
                        ),
                        backgroundColor: success ? AppColors.successGreen : AppColors.errorRed,
                      ),
                    );
                  }
                }
              },
              child: const Text('Save PIN'),
            ),
          ],
        );
      },
    );
  }

  void _showChangePasswordDialog(BuildContext context, AuthProvider authProvider) {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool obscureConfirm = true;
    bool isSaving = false;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: Theme.of(dialogContext).cardColor,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Row(
                children: [
                  Icon(LucideIcons.keyRound, color: AppColors.primaryForest),
                  SizedBox(width: 8),
                  Text('Change Password', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (errorText != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.errorRed.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            errorText!,
                            style: const TextStyle(color: AppColors.errorRed, fontSize: 12),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: currentCtrl,
                        obscureText: obscureCurrent,
                        decoration: InputDecoration(
                          labelText: 'Current Password',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureCurrent ? LucideIcons.eyeOff : LucideIcons.eye,
                              size: 16,
                            ),
                            onPressed: () => setDialogState(() => obscureCurrent = !obscureCurrent),
                          ),
                        ),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Enter your current password' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: newCtrl,
                        obscureText: obscureNew,
                        decoration: InputDecoration(
                          labelText: 'New Password',
                          helperText: 'Min 8 chars, letters & numbers',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureNew ? LucideIcons.eyeOff : LucideIcons.eye,
                              size: 16,
                            ),
                            onPressed: () => setDialogState(() => obscureNew = !obscureNew),
                          ),
                        ),
                        validator: AuthProvider.validateNewPassword,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: confirmCtrl,
                        obscureText: obscureConfirm,
                        decoration: InputDecoration(
                          labelText: 'Confirm New Password',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureConfirm ? LucideIcons.eyeOff : LucideIcons.eye,
                              size: 16,
                            ),
                            onPressed: () => setDialogState(() => obscureConfirm = !obscureConfirm),
                          ),
                        ),
                        validator: (v) =>
                            v != newCtrl.text ? 'Passwords do not match' : null,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel', style: TextStyle(color: AppColors.textGrey)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setDialogState(() {
                            isSaving = true;
                            errorText = null;
                          });
                          try {
                            await authProvider.changePassword(
                              currentPassword: currentCtrl.text,
                              newPassword: newCtrl.text,
                            );
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Password changed successfully!'),
                                  backgroundColor: AppColors.successGreen,
                                ),
                              );
                            }
                          } catch (e) {
                            setDialogState(() {
                              errorText = e.toString().replaceAll('Exception: ', '');
                              isSaving = false;
                            });
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text('Update Password'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      currentCtrl.dispose();
      newCtrl.dispose();
      confirmCtrl.dispose();
    });
  }

  void _showPhoneVerifyDialog(BuildContext context, AuthProvider authProvider) {
    final codeCtrl = TextEditingController();
    Timer? timer;
    int cooldown = 0;
    bool codeSent = false;
    bool isBusy = false;
    String? errorText;
    String? infoText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void startTimer(int secs) {
              timer?.cancel();
              if (secs <= 0) return;
              setDialogState(() => cooldown = secs);
              timer = Timer.periodic(const Duration(seconds: 1), (t) {
                if (!dialogContext.mounted) {
                  t.cancel();
                  return;
                }
                if (cooldown <= 1) {
                  t.cancel();
                  setDialogState(() => cooldown = 0);
                } else {
                  setDialogState(() => cooldown -= 1);
                }
              });
            }

            Future<void> sendOtp() async {
              if (cooldown > 0 || isBusy) return;
              setDialogState(() {
                isBusy = true;
                errorText = null;
                infoText = null;
              });
              try {
                final res = await authProvider.sendPhoneVerifyOtp();
                if (res['already_verified'] == true) {
                  await authProvider.refreshProfile();
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  return;
                }
                setDialogState(() {
                  codeSent = true;
                  infoText = res['message']?.toString() ?? 'Verification code sent via SMS.';
                });
                startTimer((res['retry_after_seconds'] as num?)?.toInt() ?? 60);
              } on SmsOtpException catch (e) {
                setDialogState(() => errorText = e.message);
                if (e.retryAfterSeconds != null && e.retryAfterSeconds! > 0) {
                  startTimer(e.retryAfterSeconds!);
                }
              } catch (e) {
                setDialogState(() => errorText = e.toString().replaceAll('Exception: ', ''));
              } finally {
                if (dialogContext.mounted) setDialogState(() => isBusy = false);
              }
            }

            Future<void> verifyOtp() async {
              final code = codeCtrl.text.trim();
              if (code.length != 6) {
                setDialogState(() => errorText = 'Enter the 6-digit SMS code.');
                return;
              }
              setDialogState(() {
                isBusy = true;
                errorText = null;
                infoText = null;
              });
              try {
                await authProvider.verifyPhoneOtp(code);
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Phone number verified successfully!'),
                      backgroundColor: AppColors.successGreen,
                    ),
                  );
                }
              } on SmsOtpException catch (e) {
                setDialogState(() => errorText = e.message);
              } catch (e) {
                setDialogState(() => errorText = e.toString().replaceAll('Exception: ', ''));
              } finally {
                if (dialogContext.mounted) setDialogState(() => isBusy = false);
              }
            }

            return AlertDialog(
              backgroundColor: Theme.of(dialogContext).cardColor,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Row(
                children: [
                  Icon(LucideIcons.smartphone, color: AppColors.primaryForest),
                  SizedBox(width: 8),
                  Text('Verify Phone', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      authProvider.userPhone.isNotEmpty
                          ? 'We will send a 6-digit verification code via SMS to ${authProvider.userPhone}.'
                          : 'Tap below to receive a 6-digit SMS code on your registered number.',
                      style: const TextStyle(fontSize: 13, color: AppColors.textGrey),
                    ),
                    const SizedBox(height: 12),
                    if (errorText != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.errorRed.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          errorText!,
                          style: const TextStyle(color: AppColors.errorRed, fontSize: 12),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (infoText != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.successGreen.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.successGreen.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          infoText!,
                          style: const TextStyle(color: AppColors.successGreen, fontSize: 12),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (codeSent) ...[
                      TextField(
                        controller: codeCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        textAlign: TextAlign.center,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 6,
                        ),
                        decoration: InputDecoration(
                          labelText: '6-Digit Code',
                          counterText: '',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: isBusy || cooldown > 0 ? null : sendOtp,
                          child: Text(
                            cooldown > 0 ? 'Resend in ${cooldown}s' : 'Resend Code',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isBusy ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Close', style: TextStyle(color: AppColors.textGrey)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: isBusy
                      ? null
                      : codeSent
                          ? verifyOtp
                          : cooldown > 0
                              ? null
                              : sendOtp,
                  child: isBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : Text(
                          codeSent
                              ? 'Verify Code'
                              : (cooldown > 0 ? 'Wait ${cooldown}s' : 'Send SMS Code'),
                        ),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      timer?.cancel();
      codeCtrl.dispose();
    });
  }

  void _showDeleteAccountDialog(BuildContext context, AuthProvider authProvider) {
    final pwdCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool obscure = true;
    bool isDeleting = false;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: Theme.of(dialogContext).cardColor,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Row(
                children: [
                  Icon(LucideIcons.alertTriangle, color: AppColors.errorRed),
                  SizedBox(width: 8),
                  Text(
                    'Delete Account',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.errorRed,
                    ),
                  ),
                ],
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'This permanently removes your login and personal profile data. Please clear any wallet balance and unlock active budgets first. This cannot be undone.',
                        style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textGrey),
                      ),
                      const SizedBox(height: 14),
                      if (errorText != null) ...[
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.errorRed.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            errorText!,
                            style: const TextStyle(color: AppColors.errorRed, fontSize: 12),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: pwdCtrl,
                        obscureText: obscure,
                        decoration: InputDecoration(
                          labelText: 'Confirm Password',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscure ? LucideIcons.eyeOff : LucideIcons.eye,
                              size: 16,
                            ),
                            onPressed: () => setDialogState(() => obscure = !obscure),
                          ),
                        ),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Enter your password to confirm' : null,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isDeleting ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel', style: TextStyle(color: AppColors.textGrey)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.errorRed,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: isDeleting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setDialogState(() {
                            isDeleting = true;
                            errorText = null;
                          });
                          try {
                            final message = await authProvider.deleteAccount(
                              password: pwdCtrl.text,
                            );
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(message),
                                  backgroundColor: AppColors.successGreen,
                                ),
                              );
                              Navigator.of(context).popUntil((route) => route.isFirst);
                            }
                          } catch (e) {
                            setDialogState(() {
                              errorText = e.toString().replaceAll('Exception: ', '');
                              isDeleting = false;
                            });
                          }
                        },
                  child: isDeleting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text('Permanently Delete'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      pwdCtrl.dispose();
    });
  }
}
