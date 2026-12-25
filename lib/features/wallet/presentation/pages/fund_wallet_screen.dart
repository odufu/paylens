import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/paystack_fee_utils.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:mspay/features/wallet/presentation/pages/paystack_webview_page.dart';
import 'package:mspay/features/wallet/presentation/widgets/paystack_transfer_modal.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';
import 'package:url_launcher/url_launcher.dart';

class FundWalletScreen extends StatefulWidget {
  const FundWalletScreen({super.key});

  @override
  State<FundWalletScreen> createState() => _FundWalletScreenState();
}

class _FundWalletScreenState extends State<FundWalletScreen> {
  final TextEditingController _depositController = TextEditingController();
  bool _isInitializingPayment = false;
  double _enteredAmount = 0.0;

  @override
  void initState() {
    super.initState();
    _depositController.addListener(_onAmountChanged);
  }

  void _onAmountChanged() {
    final cleaned = _depositController.text.replaceAll(',', '').trim();
    final parsed = double.tryParse(cleaned) ?? 0.0;
    if (parsed != _enteredAmount) {
      setState(() => _enteredAmount = parsed);
    }
  }

  @override
  void dispose() {
    _depositController.removeListener(_onAmountChanged);
    _depositController.dispose();
    super.dispose();
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Account number copied to clipboard!'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  Future<void> _fundWithPaystack(WalletProvider walletProvider) async {
    final amtText = _depositController.text.replaceAll(',', '').trim();
    final double? amount = double.tryParse(amtText);

    if (amount == null || amount < PaystackFeeUtils.minDepositNaira) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.trRead('min_fund_error'))),
      );
      return;
    }

    setState(() => _isInitializingPayment = true);

    try {
      BrandedLoadingOverlay.show(context, message: context.trRead('fund_generating_account'));
      final data = await walletProvider.initiateBankTransfer(amount);
      if (!mounted) return;
      BrandedLoadingOverlay.hide(context);

      final auth = Provider.of<AuthProvider>(context, listen: false);
      final rawName = auth.userFullName.trim();
      final firstName = rawName.isNotEmpty ? rawName.split(RegExp(r'\s+')).first : 'there';

      final session = PaystackTransferSession.fromJson(data);
      final outcome = await showPaystackTransferModal(
        context,
        session: session,
        customerFirstName: firstName,
        onFundedRefresh: () => walletProvider.loadState(),
      );

      if (!mounted) return;
      if (outcome == 'success') {
        _depositController.clear();
      } else if (outcome == 'regenerate') {
        setState(() => _isInitializingPayment = false);
        await _fundWithPaystack(walletProvider);
        return;
      } else if (outcome == 'fallback_checkout') {
        setState(() => _isInitializingPayment = false);
        await _fundWithPaystackCheckout(walletProvider);
        return;
      }
    } catch (e) {
      if (!mounted) return;
      BrandedLoadingOverlay.hide(context);
      final msg = e.toString().replaceAll('Exception: ', '');
      if (msg.startsWith('FALLBACK_CHECKOUT:')) {
        final cleanMsg = msg.replaceFirst('FALLBACK_CHECKOUT:', '').trim();
        final useCheckout = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(context.trRead('fund_fallback_title')),
            content: Text(context.trRead('fund_fallback_body', {'reason': cleanMsg})),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.trRead('cancel'))),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                child: Text(context.trRead('fund_continue_checkout')),
              ),
            ],
          ),
        );
        if (useCheckout == true && mounted) {
          setState(() => _isInitializingPayment = false);
          await _fundWithPaystackCheckout(walletProvider);
          return;
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to generate transfer account: $msg'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isInitializingPayment = false);
      }
    }
  }

  Future<void> _fundWithPaystackCheckout(WalletProvider walletProvider) async {
    final amtText = _depositController.text.replaceAll(',', '').trim();
    final double? amount = double.tryParse(amtText);

    if (amount == null || amount < PaystackFeeUtils.minDepositNaira) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.trRead('min_fund_error'))),
      );
      return;
    }

    setState(() {
      _isInitializingPayment = true;
    });

    try {
      BrandedLoadingOverlay.show(context, message: context.trRead('initializing_payment'));
      final authUrl = await walletProvider.initializePayment(
        amount,
        callbackUrl: kIsWeb ? Uri.base.origin : null,
      );
      if (authUrl == null || authUrl.isEmpty) {
        throw Exception('Authorization URL is empty.');
      }

      if (mounted) {
        BrandedLoadingOverlay.hide(context);
        
        if (kIsWeb) {
          final uri = Uri.parse(authUrl);
          if (await canLaunchUrl(uri)) {
            await launchUrl(
              uri,
              mode: LaunchMode.platformDefault,
              webOnlyWindowName: '_self',
            );
          } else {
            throw Exception('Could not launch payment URL.');
          }
        } else {
          final bool? success = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (context) => PaystackWebViewPage(initialUrl: authUrl),
            ),
          );
          debugPrint("Payment WebView closed. Status: $success");
        }
      }

      await walletProvider.loadState();
      _depositController.clear();
    } catch (e) {
      if (mounted) {
        BrandedLoadingOverlay.hide(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to initialize payment: ${e.toString().replaceAll('Exception: ', '')}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isInitializingPayment = false;
        });
      }
    }
  }


  @override
  Widget build(BuildContext context) {
    final walletProvider = Provider.of<WalletProvider>(context);
    final authProvider = Provider.of<AuthProvider>(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('fund_wallet')),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 960),
          child: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // HEADING INFO CARD
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primaryForest.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primaryForest.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.info, color: AppColors.primaryForest, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.tr('fund_info'),
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.primaryForest,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // DIGITAL WALLET DETAILS CARD
            Text(
              context.tr('digital_wallet_details'),
              style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            _buildDigitalWalletCard(
              walletId: authProvider.userId.isNotEmpty
                  ? 'PL-${authProvider.userId.substring(0, 8).toUpperCase()}'
                  : 'PL-UNASSIGNED',
              accountName: authProvider.userFullName,
              balanceText: CurrencyFormatter.format(walletProvider.balance),
              isDark: isDark,
            ),
            const SizedBox(height: 24),

            // PAYSTACK GATEWAY DEPOSIT CARD
            Text(
              context.tr('fund_instant_header'),
              style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? Colors.grey.shade900 : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  TextField(
                    controller: _depositController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: context.tr('amount_to_fund'),
                      hintText: 'Enter amount (e.g., 2000)',
                      prefixIcon: const Icon(LucideIcons.banknote),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildFeeBreakdownCard(isDark),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _isInitializingPayment ? null : () => _fundWithPaystack(walletProvider),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isInitializingPayment
                          ? SizedBox(
                              width: 24,
                              height: 24,
                              child: BrandedSpinner(radius: 12),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(LucideIcons.landmark, size: 20),
                                const SizedBox(width: 8),
                                Text(
                                  context.tr('fund_wallet'),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: _isInitializingPayment ? null : () => _fundWithPaystackCheckout(walletProvider),
                    icon: const Icon(LucideIcons.creditCard, size: 15),
                    label: Text(
                      context.tr('fund_use_card_ussd'),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          ],
        ),
      ),
        ),
      ),
    );
  }



  Widget _buildFeeBreakdownCard(bool isDark) {
    final hasAmount = _enteredAmount >= PaystackFeeUtils.minDepositNaira;
    final fee = hasAmount ? PaystackFeeUtils.estimateFee(_enteredAmount) : 0.0;
    final netCredit = hasAmount ? PaystackFeeUtils.estimateNetCredit(_enteredAmount) : 0.0;
    final borderColor = isDark ? const Color(0xFF2B313C) : const Color(0xFFDCE5DF);
    final bgColor = isDark ? const Color(0xFF14181F) : const Color(0xFFF6FAF7);
    final labelColor = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;
    final valueColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(context.tr('amount_funded'), style: TextStyle(fontSize: 12.5, color: labelColor)),
              Text(
                hasAmount ? CurrencyFormatter.format(_enteredAmount) : '₦0.00',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: valueColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(context.tr('paystack_charge'), style: TextStyle(fontSize: 12.5, color: labelColor)),
              Text(
                hasAmount ? '−${CurrencyFormatter.format(fee)}' : '−₦0.00',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.errorRed,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: borderColor),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('wallet_receive'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: valueColor),
              ),
              Text(
                hasAmount ? CurrencyFormatter.format(netCredit) : '₦0.00',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.bold,
                  color: isDark ? const Color(0xFF4ADE80) : AppColors.successGreen,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            context.tr('paystack_fee_note'),
            style: TextStyle(fontSize: 10.5, height: 1.35, color: labelColor),
          ),
        ],
      ),
    );
  }

  Widget _buildDigitalWalletCard({
    required String walletId,
    required String accountName,
    required String balanceText,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(24),
      height: 200,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primaryForest, Color(0xFF034F32), Color(0xFF023220)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryForest.withValues(alpha: 0.35),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Row 1: Logo and Wallet Status
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(LucideIcons.wallet, color: AppColors.accentLime, size: 24),
                  SizedBox(width: 8),
                  Text(
                    'PAYLENZE',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.accentLime,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.checkCircle2, color: AppColors.textDark, size: 10),
                    SizedBox(width: 4),
                    Text(
                      'ACTIVE',
                      style: TextStyle(
                        color: AppColors.textDark,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          
          // Row 2: Balance display
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('available_balance'),
                style: const TextStyle(
                  color: AppColors.textLightGrey,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                balanceText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          
          // Row 3: Account Name & Wallet ID
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'WALLET HOLDER',
                      style: TextStyle(
                        color: AppColors.textLightGrey,
                        fontWeight: FontWeight.bold,
                        fontSize: 10,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      accountName.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'WALLET ID',
                    style: TextStyle(
                      color: AppColors.textLightGrey,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        walletId,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => _copyToClipboard(walletId),
                        child: Icon(
                          LucideIcons.copy,
                          color: Colors.white.withValues(alpha: 0.7),
                          size: 14,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
