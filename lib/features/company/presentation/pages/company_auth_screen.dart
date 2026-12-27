import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:mspay/core/services/network_status_provider.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/company/data/models/organization_model.dart';
import 'package:mspay/features/company/presentation/pages/company_console_screen.dart';
import 'package:mspay/features/company/presentation/state/company_provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';

/// Branded PayLenze Business Login & Company Registration Screen.
/// Supports both fresh company sign-ups and existing personal users upgrading to a Company Console.
class CompanyAuthScreen extends StatefulWidget {
  final int initialTab; // 0 = Sign In, 1 = Register Company
  final bool registerOnlyForCurrentUser;

  const CompanyAuthScreen({
    super.key,
    this.initialTab = 0,
    this.registerOnlyForCurrentUser = false,
  });

  @override
  State<CompanyAuthScreen> createState() => _CompanyAuthScreenState();
}

class _CompanyAuthScreenState extends State<CompanyAuthScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _loginFormKey = GlobalKey<FormState>();
  final _regFormKey = GlobalKey<FormState>();

  // Login controllers
  final _loginPhoneCtrl = TextEditingController();
  final _loginPassCtrl = TextEditingController();
  bool _obscureLoginPass = true;

  // Owner signup controllers
  final _ownerNameCtrl = TextEditingController();
  final _ownerPhoneCtrl = TextEditingController();
  final _ownerEmailCtrl = TextEditingController();
  final _ownerPassCtrl = TextEditingController();
  bool _obscureRegPass = true;

  // Company details controllers
  final _companyNameCtrl = TextEditingController();
  final _industryCtrl = TextEditingController();
  final _rcNumberCtrl = TextEditingController();
  final _tinCtrl = TextEditingController();
  final _companyEmailCtrl = TextEditingController();
  final _companyPhoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _monthlyBudgetCtrl = TextEditingController();

  String _businessType = 'company';
  String _staffSize = '1-10';
  String _selectedState = 'Lagos';

  bool get _isAlreadySignedIn =>
      SupabaseService.client.auth.currentUser != null;

  @override
  void initState() {
    super.initState();
    final startIndex = widget.registerOnlyForCurrentUser ? 1 : widget.initialTab;
    _tabController = TabController(length: 2, vsync: this, initialIndex: startIndex);
    _prefillFromAuthIfSignedIn();
  }

  void _prefillFromAuthIfSignedIn() {
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) return;
    if (_ownerNameCtrl.text.isEmpty) _ownerNameCtrl.text = auth.userFullName;
    if (_contactCtrl.text.isEmpty) _contactCtrl.text = auth.userFullName;
    if (_companyPhoneCtrl.text.isEmpty && auth.userPhone.isNotEmpty) {
      _companyPhoneCtrl.text = auth.userPhone;
    }
    if (_companyEmailCtrl.text.isEmpty &&
        auth.userEmail.isNotEmpty &&
        !auth.userEmail.endsWith('@users.paylenze.com')) {
      _companyEmailCtrl.text = auth.userEmail;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _loginPhoneCtrl.dispose();
    _loginPassCtrl.dispose();
    _ownerNameCtrl.dispose();
    _ownerPhoneCtrl.dispose();
    _ownerEmailCtrl.dispose();
    _ownerPassCtrl.dispose();
    _companyNameCtrl.dispose();
    _industryCtrl.dispose();
    _rcNumberCtrl.dispose();
    _tinCtrl.dispose();
    _companyEmailCtrl.dispose();
    _companyPhoneCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _websiteCtrl.dispose();
    _contactCtrl.dispose();
    _monthlyBudgetCtrl.dispose();
    super.dispose();
  }

  void _showError(String title, String message) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<bool> _checkOnline() async {
    final isOnline = context.read<NetworkStatusProvider>().isOnline;
    if (!isOnline) {
      _showError('No Internet Connection', 'Please check your network settings and try again.');
      return false;
    }
    return true;
  }

  Future<void> _handleCompanyLogin() async {
    if (!_loginFormKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final company = context.read<CompanyProvider>();
    final wallet = context.read<WalletProvider>();
    if (!await _checkOnline()) return;
    if (!mounted) return;

    try {
      BrandedLoadingOverlay.show(context, message: 'Signing into Business Console...');
      await auth.signIn(
        phone: PhoneUtils.normalize(_loginPhoneCtrl.text),
        password: _loginPassCtrl.text.trim(),
      );
      final org = await company.loadMyOrganization();
      await wallet.loadState();
      BrandedLoadingOverlay.dismiss();

      if (!mounted) return;
      if (org != null) {
        company.setPreferPersonalApp(false);
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const CompanyConsoleScreen(isRootHome: true)),
          (route) => false,
        );
      } else {
        _prefillFromAuthIfSignedIn();
        _tabController.animateTo(1);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Signed in! Complete your company details below to activate your console.'),
            backgroundColor: AppColors.primaryForest,
          ),
        );
      }
    } catch (e) {
      BrandedLoadingOverlay.dismiss();
      _showError('Company Sign-In Failed', e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> _handleCompanyRegister() async {
    if (!_regFormKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final company = context.read<CompanyProvider>();
    final wallet = context.read<WalletProvider>();
    if (!await _checkOnline()) return;
    if (!mounted) return;

    final budgetRaw = _monthlyBudgetCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '');
    final monthlyBudget = double.tryParse(budgetRaw) ?? 0.0;

    try {
      BrandedLoadingOverlay.show(
        context,
        message: _isAlreadySignedIn
            ? 'Setting up Company Console...'
            : 'Creating company account...',
      );

      if (!_isAlreadySignedIn) {
        final ownerEmail = _ownerEmailCtrl.text.trim();
        await auth.signUp(
          phone: PhoneUtils.normalize(_ownerPhoneCtrl.text),
          password: _ownerPassCtrl.text.trim(),
          fullName: _ownerNameCtrl.text.trim(),
          email: ownerEmail.isNotEmpty ? ownerEmail : null,
        );

        // If backend requires phone/email verification before issuing a session, guide cleanly
        if (SupabaseService.client.auth.currentUser == null) {
          BrandedLoadingOverlay.dismiss();
          if (!mounted) return;
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              icon: Icon(
                LucideIcons.checkCircle2,
                color: Theme.of(ctx).brightness == Brightness.dark
                    ? AppColors.accentLime
                    : AppColors.primaryForest,
                size: 46,
              ),
              title: const Text('Owner Account Created!', style: TextStyle(fontWeight: FontWeight.bold)),
              content: const Text(
                'Your owner profile has been created. Sign in using the Company Login tab to finish saving your organization details and open your console.',
                textAlign: TextAlign.center,
              ),
              actionsAlignment: MainAxisAlignment.center,
              actions: [
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _loginPhoneCtrl.text = _ownerPhoneCtrl.text.trim();
                    _tabController.animateTo(0);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Go to Company Login'),
                ),
              ],
            ),
          );
          return;
        }
      }

      await company.registerOrganization(
        companyName: _companyNameCtrl.text.trim(),
        businessType: _businessType,
        industry: _industryCtrl.text.trim(),
        rcNumber: _rcNumberCtrl.text.trim(),
        tin: _tinCtrl.text.trim(),
        companyEmail: _companyEmailCtrl.text.trim().isNotEmpty
            ? _companyEmailCtrl.text.trim()
            : _ownerEmailCtrl.text.trim(),
        companyPhone: _companyPhoneCtrl.text.trim().isNotEmpty
            ? PhoneUtils.normalize(_companyPhoneCtrl.text)
            : (_ownerPhoneCtrl.text.trim().isNotEmpty
                ? PhoneUtils.normalize(_ownerPhoneCtrl.text)
                : auth.userPhone),
        address: _addressCtrl.text.trim(),
        city: _cityCtrl.text.trim(),
        state: _selectedState,
        staffSize: _staffSize,
        website: _websiteCtrl.text.trim(),
        contactPersonName: _contactCtrl.text.trim().isNotEmpty
            ? _contactCtrl.text.trim()
            : auth.userFullName,
        monthlyBudgetTarget: monthlyBudget,
      );
      await wallet.loadState();
      BrandedLoadingOverlay.dismiss();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Welcome to PayLenze Business — ${_companyNameCtrl.text.trim()}!'),
          backgroundColor: AppColors.successGreen,
        ),
      );
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const CompanyConsoleScreen(isRootHome: true)),
        (route) => false,
      );
    } catch (e) {
      BrandedLoadingOverlay.dismiss();
      _showError('Registration Failed', e.toString().replaceAll('Exception: ', ''));
    }
  }

  InputDecoration _dec(String label, {String? hint, IconData? icon, Widget? suffix}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon != null ? Icon(icon, size: 18) : null,
      suffixIcon: suffix,
      filled: true,
      fillColor: isDark ? const Color(0xFF1E242B) : const Color(0xFFF4F6F5),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: isDark ? const Color(0xFF2D3540) : Colors.grey.shade300),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: isDark ? const Color(0xFF2D3540) : Colors.grey.shade300),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: isDark ? AppColors.accentLime : AppColors.primaryForest,
          width: 1.6,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF15191E) : Colors.white;
    final textColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0C1013) : const Color(0xFFEDF2EF),
      body: Stack(
        children: [
          // Top hero gradient
          Container(
            height: 270,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF003522), AppColors.primaryForest, Color(0xFF066341)],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Top bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(LucideIcons.arrowLeft, color: Colors.white),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.accentLime.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: AppColors.accentLime.withValues(alpha: 0.55)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.building2, size: 13, color: AppColors.accentLime),
                            SizedBox(width: 6),
                            Text(
                              'PAYLENZE BUSINESS',
                              style: TextStyle(
                                color: AppColors.accentLime,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Column(
                          children: [
                            const SizedBox(height: 6),
                            const Text(
                              'Company & Organization Console',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Track utility & communication spend, save staff/meter beneficiary lists, and schedule bulk renewals.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.82),
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 18),

                            Container(
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isDark ? const Color(0xFF262B36) : Colors.grey.shade200,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                                    blurRadius: 24,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Column(
                                children: [
                                  if (!widget.registerOnlyForCurrentUser) ...[
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF1E242B) : const Color(0xFFF0F4F2),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        padding: const EdgeInsets.all(4),
                                        child: TabBar(
                                          controller: _tabController,
                                          indicator: BoxDecoration(
                                            color: AppColors.primaryForest,
                                            borderRadius: BorderRadius.circular(9),
                                          ),
                                          indicatorSize: TabBarIndicatorSize.tab,
                                          labelColor: AppColors.accentLime,
                                          unselectedLabelColor: muted,
                                          labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                          dividerColor: Colors.transparent,
                                          tabs: const [
                                            Tab(text: 'Company Login'),
                                            Tab(text: 'Register Company'),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],

                                  AnimatedBuilder(
                                    animation: _tabController,
                                    builder: (_, _) {
                                      return Padding(
                                        padding: const EdgeInsets.all(20),
                                        child: _tabController.index == 0 && !widget.registerOnlyForCurrentUser
                                            ? _buildLoginForm(textColor, muted)
                                            : _buildRegisterForm(textColor, muted),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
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

  Widget _buildLoginForm(Color textColor, Color muted) {
    return Form(
      key: _loginFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sign in to your organization',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: textColor),
          ),
          const SizedBox(height: 4),
          Text(
            'Use your registered PayLenze owner phone number and password.',
            style: TextStyle(fontSize: 12.5, color: muted),
          ),
          const SizedBox(height: 18),
          TextFormField(
            controller: _loginPhoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: _dec('Owner Phone Number', hint: '08031234567', icon: LucideIcons.phone),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Enter your phone number';
              if (PhoneUtils.normalize(v).length < 10) return 'Enter a valid Nigerian phone number';
              return null;
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _loginPassCtrl,
            obscureText: _obscureLoginPass,
            decoration: _dec(
              'Password',
              icon: LucideIcons.lock,
              suffix: IconButton(
                onPressed: () => setState(() => _obscureLoginPass = !_obscureLoginPass),
                icon: Icon(_obscureLoginPass ? LucideIcons.eyeOff : LucideIcons.eye, size: 18),
              ),
            ),
            validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _handleCompanyLogin,
              icon: const Icon(LucideIcons.logIn, size: 18),
              label: const Text('Open Company Console', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: AppColors.accentLime,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => _tabController.animateTo(1),
            child: const Text('New organization? Register your company →'),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterForm(Color textColor, Color muted) {
    return Form(
      key: _regFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 16),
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
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.accentLime.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.gift, color: AppColors.accentLime, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('company_welcome_bonus_title'),
                        style: const TextStyle(
                          color: AppColors.accentLime,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.tr('company_welcome_bonus_sub'),
                        style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!_isAlreadySignedIn) ...[
            _sectionHeader('1. Account Owner Details', LucideIcons.userCheck, textColor),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (_, c) {
                final wide = c.maxWidth >= 520;
                final f1 = TextFormField(
                  controller: _ownerNameCtrl,
                  decoration: _dec('Owner Full Name *', hint: 'e.g. Adebayo Musa', icon: LucideIcons.user),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Enter owner full name' : null,
                );
                final f2 = TextFormField(
                  controller: _ownerPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: _dec('Owner Phone *', hint: '08031234567', icon: LucideIcons.phone),
                  validator: (v) => (v == null || PhoneUtils.normalize(v).length < 10) ? 'Enter valid phone' : null,
                );
                final f3 = TextFormField(
                  controller: _ownerEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: _dec('Owner Email (optional)', hint: 'owner@company.com', icon: LucideIcons.mail),
                );
                final f4 = TextFormField(
                  controller: _ownerPassCtrl,
                  obscureText: _obscureRegPass,
                  decoration: _dec(
                    'Password *',
                    hint: '8+ chars with letter & number',
                    icon: LucideIcons.lock,
                    suffix: IconButton(
                      onPressed: () => setState(() => _obscureRegPass = !_obscureRegPass),
                      icon: Icon(_obscureRegPass ? LucideIcons.eyeOff : LucideIcons.eye, size: 18),
                    ),
                  ),
                  validator: AuthProvider.validateNewPassword,
                );
                return Column(
                  children: [
                    if (wide) Row(children: [Expanded(child: f1), const SizedBox(width: 12), Expanded(child: f2)])
                    else Column(children: [f1, const SizedBox(height: 12), f2]),
                    const SizedBox(height: 12),
                    if (wide) Row(children: [Expanded(child: f3), const SizedBox(width: 12), Expanded(child: f4)])
                    else Column(children: [f3, const SizedBox(height: 12), f4]),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
          ] else ...[
            Builder(
              builder: (bannerCtx) {
                final isDarkBanner = Theme.of(bannerCtx).brightness == Brightness.dark;
                return Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: isDarkBanner
                        ? const Color(0xFF13221C)
                        : AppColors.primaryForest.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDarkBanner
                          ? AppColors.accentLime.withValues(alpha: 0.3)
                          : AppColors.primaryForest.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.badgeCheck,
                        color: isDarkBanner ? AppColors.accentLime : AppColors.primaryForest,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Registering under your signed-in account (${context.read<AuthProvider>().userFullName}). Your existing wallet & bulk lists will stay connected.',
                          style: TextStyle(fontSize: 12, color: textColor),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],

          _sectionHeader(
            _isAlreadySignedIn ? 'Company / Organization Details' : '2. Company / Organization Details',
            LucideIcons.building2,
            textColor,
          ),
          const SizedBox(height: 10),

          TextFormField(
            controller: _companyNameCtrl,
            decoration: _dec('Company / Organization Name *', hint: 'e.g. Greenfield Logistics Ltd', icon: LucideIcons.building2),
            validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your company or organization name' : null,
          ),
          const SizedBox(height: 12),

          LayoutBuilder(
            builder: (_, c) {
              final wide = c.maxWidth >= 520;
              final typeField = DropdownButtonFormField<String>(
                initialValue: _businessType,
                isExpanded: true,
                decoration: _dec('Organization Type *', icon: LucideIcons.briefcase),
                items: OrganizationModel.businessTypes.entries
                    .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: (v) => setState(() => _businessType = v ?? 'company'),
              );
              final industryField = TextFormField(
                controller: _industryCtrl,
                decoration: _dec('Industry / Sector', hint: 'e.g. Logistics, Education, Retail', icon: LucideIcons.layers),
              );
              final rcField = TextFormField(
                controller: _rcNumberCtrl,
                decoration: _dec('CAC / RC Number (optional)', hint: 'e.g. RC 1234567', icon: LucideIcons.fileBadge),
              );
              final tinField = TextFormField(
                controller: _tinCtrl,
                decoration: _dec('Tax ID / TIN (optional)', hint: 'e.g. 12345678-0001', icon: LucideIcons.hash),
              );
              final cEmail = TextFormField(
                controller: _companyEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: _dec('Company Email', hint: 'accounts@company.com', icon: LucideIcons.mail),
              );
              final cPhone = TextFormField(
                controller: _companyPhoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: _dec('Company Phone', hint: '08031234567', icon: LucideIcons.phoneCall),
              );
              final cityField = TextFormField(
                controller: _cityCtrl,
                decoration: _dec('City / Town', hint: 'e.g. Ikeja, Wuse', icon: LucideIcons.mapPin),
              );
              final stateField = DropdownButtonFormField<String>(
                initialValue: _selectedState,
                isExpanded: true,
                decoration: _dec('State *', icon: LucideIcons.map),
                items: OrganizationModel.nigerianStates
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) => setState(() => _selectedState = v ?? 'Lagos'),
              );
              final staffField = DropdownButtonFormField<String>(
                initialValue: _staffSize,
                isExpanded: true,
                decoration: _dec('Team / Beneficiary Size', icon: LucideIcons.users),
                items: OrganizationModel.staffSizeOptions
                    .map((s) => DropdownMenuItem(value: s, child: Text('$s people')))
                    .toList(),
                onChanged: (v) => setState(() => _staffSize = v ?? '1-10'),
              );
              final budgetField = TextFormField(
                controller: _monthlyBudgetCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: _dec('Monthly Utility Budget Target (₦)', hint: 'e.g. 150000', icon: LucideIcons.wallet),
              );
              final contactField = TextFormField(
                controller: _contactCtrl,
                decoration: _dec('Primary Contact Person', hint: 'e.g. Finance Manager / Admin', icon: LucideIcons.userCog),
              );
              final webField = TextFormField(
                controller: _websiteCtrl,
                decoration: _dec('Website (optional)', hint: 'https://yourcompany.com', icon: LucideIcons.globe),
              );

              return Column(
                children: [
                  if (wide) Row(children: [Expanded(child: typeField), const SizedBox(width: 12), Expanded(child: industryField)])
                  else Column(children: [typeField, const SizedBox(height: 12), industryField]),
                  const SizedBox(height: 12),
                  if (wide) Row(children: [Expanded(child: rcField), const SizedBox(width: 12), Expanded(child: tinField)])
                  else Column(children: [rcField, const SizedBox(height: 12), tinField]),
                  const SizedBox(height: 12),
                  if (wide) Row(children: [Expanded(child: cEmail), const SizedBox(width: 12), Expanded(child: cPhone)])
                  else Column(children: [cEmail, const SizedBox(height: 12), cPhone]),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _addressCtrl,
                    decoration: _dec('Office / Organization Address', hint: 'Street address & landmark', icon: LucideIcons.home),
                  ),
                  const SizedBox(height: 12),
                  if (wide) Row(children: [Expanded(child: cityField), const SizedBox(width: 12), Expanded(child: stateField)])
                  else Column(children: [cityField, const SizedBox(height: 12), stateField]),
                  const SizedBox(height: 12),
                  if (wide) Row(children: [Expanded(child: staffField), const SizedBox(width: 12), Expanded(child: budgetField)])
                  else Column(children: [staffField, const SizedBox(height: 12), budgetField]),
                  const SizedBox(height: 12),
                  if (wide) Row(children: [Expanded(child: contactField), const SizedBox(width: 12), Expanded(child: webField)])
                  else Column(children: [contactField, const SizedBox(height: 12), webField]),
                ],
              );
            },
          ),

          const SizedBox(height: 22),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _handleCompanyRegister,
              icon: const Icon(LucideIcons.rocket, size: 18),
              label: Text(
                _isAlreadySignedIn ? 'Create Company Console' : 'Register Company & Launch Console',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryForest,
                foregroundColor: AppColors.accentLime,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
          if (!widget.registerOnlyForCurrentUser) ...[
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => _tabController.animateTo(0),
              child: const Text('Already have a company account? Sign in →'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, IconData icon, Color textColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        Icon(icon, size: 16, color: isDark ? AppColors.accentLime : AppColors.primaryForest),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: textColor),
        ),
      ],
    );
  }
}
