import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/presentation/widgets/transaction_security_gate.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/utilities/presentation/widgets/receipt_modal.dart';
import 'package:mspay/features/wallet/data/models/beneficiary_model.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';

class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key});

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  final _formKey = GlobalKey<FormState>();
  final _uuid = const Uuid();

  final TextEditingController _walletPhoneController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _narrativeController = TextEditingController();

  // Wallet ID lookup state
  Timer? _lookupDebounce;
  bool _isLookingUpWallet = false;
  WalletRecipientPreview? _walletRecipient;
  String? _lastLookedUpPhone;
  int _lookupSeq = 0;
  String? _pendingIdempotencyKey;
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    _walletPhoneController.addListener(_onWalletPhoneChanged);
    _amountController.addListener(_onAmountOrNoteChanged);
    _narrativeController.addListener(_onAmountOrNoteChanged);
  }

  @override
  void dispose() {
    _lookupDebounce?.cancel();
    _walletPhoneController.removeListener(_onWalletPhoneChanged);
    _amountController.removeListener(_onAmountOrNoteChanged);
    _narrativeController.removeListener(_onAmountOrNoteChanged);
    _walletPhoneController.dispose();
    _amountController.dispose();
    _narrativeController.dispose();
    super.dispose();
  }

  void _onAmountOrNoteChanged() {
    _pendingIdempotencyKey = null;
    if (mounted) setState(() {});
  }

  void _onWalletPhoneChanged() {
    _pendingIdempotencyKey = null;
    _lookupDebounce?.cancel();

    final raw = _walletPhoneController.text.trim();
    final digits = raw.replaceAll(RegExp(r'\D'), '');

    // Trigger instant lookup as soon as the user finishes typing a phone number
    if (PhoneUtils.isValid(raw) && digits.length >= 10) {
      final normalized = PhoneUtils.normalize(raw);
      if (normalized == _lastLookedUpPhone && _walletRecipient != null) return;
      _lookupDebounce = Timer(const Duration(milliseconds: 260), () {
        _lookupWalletRecipient(raw, normalized);
      });
    } else {
      if (_walletRecipient != null || _isLookingUpWallet || _lastLookedUpPhone != null) {
        setState(() {
          _walletRecipient = null;
          _isLookingUpWallet = false;
          _lastLookedUpPhone = null;
        });
      }
    }
  }

  Future<void> _lookupWalletRecipient(String rawPhone, String normalizedPhone) async {
    final seq = ++_lookupSeq;
    setState(() {
      _isLookingUpWallet = true;
      _lastLookedUpPhone = normalizedPhone;
    });

    final wallet = Provider.of<WalletProvider>(context, listen: false);
    final result = await wallet.lookupWalletByPhone(rawPhone);
    if (!mounted || seq != _lookupSeq) return;

    setState(() {
      _isLookingUpWallet = false;
      _walletRecipient = result;
    });
  }

  void _selectBeneficiary(BeneficiaryModel beneficiary) {
    _walletPhoneController.text = beneficiary.accountNumber;
    _walletPhoneController.selection = TextSelection.fromPosition(
      TextPosition(offset: _walletPhoneController.text.length),
    );
    if (PhoneUtils.isValid(beneficiary.accountNumber)) {
      _lookupWalletRecipient(
        beneficiary.accountNumber,
        PhoneUtils.normalize(beneficiary.accountNumber),
      );
    }
  }

  Future<void> _submitWalletTransfer(WalletProvider walletProvider) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final recipient = _walletRecipient;
    if (recipient == null || !recipient.found) {
      _showSnack('Enter a registered PayLenze phone number first.', isError: true);
      return;
    }
    if (recipient.isSelf) {
      _showSnack('You cannot transfer funds to your own wallet.', isError: true);
      return;
    }
    if (!recipient.accountActive) {
      _showSnack('This recipient wallet cannot receive transfers right now.', isError: true);
      return;
    }

    final amount = double.tryParse(_amountController.text.replaceAll(',', '').trim()) ?? 0.0;
    if (amount < 10) {
      _showSnack('Minimum wallet transfer amount is ₦10.00.', isError: true);
      return;
    }
    final fee = walletProvider.computeP2pTransferFee(amount);
    final totalDebit = amount + fee;
    if (totalDebit > walletProvider.balance) {
      _showSnack(
        'Insufficient balance. Needed: ${CurrencyFormatter.format(totalDebit)}${fee > 0 ? ' (incl. ${CurrencyFormatter.format(fee)} fee).' : '.'}',
        isError: true,
      );
      return;
    }

    final authorized = await TransactionSecurityGate.authorize(
      context,
      reason:
          'Send ${CurrencyFormatter.format(amount)}${fee > 0 ? ' (+${CurrencyFormatter.format(fee)} fee)' : ''} to ${recipient.fullName} (${recipient.walletId})',
    );
    if (!authorized || !mounted) return;

    _pendingIdempotencyKey ??= _uuid.v4();
    setState(() => _isSending = true);

    final result = await walletProvider.transferToWallet(
      recipientPhone: recipient.phoneE164.isNotEmpty
          ? recipient.phoneE164
          : _walletPhoneController.text.trim(),
      amount: amount,
      narrative: _narrativeController.text.trim(),
      idempotencyKey: _pendingIdempotencyKey,
    );

    if (!mounted) return;
    setState(() => _isSending = false);

    if (result != null && result['success'] == true) {
      _pendingIdempotencyKey = null;
      final refId = (result['reference'] ?? 'PL-W2W').toString();
      final recipientName = (result['recipient_name'] ?? recipient.fullName).toString();
      final recipientWalletId = (result['recipient_wallet_id'] ?? recipient.walletId).toString();
      final totalDebited = (result['total_debited'] as num?)?.toDouble() ?? totalDebit;

      final narrative = _narrativeController.text.trim();
      final transferFee = (result['fee'] as num?)?.toDouble() ?? (totalDebited - amount).clamp(0.0, totalDebited);
      _amountController.clear();
      _narrativeController.clear();

      ReceiptModal.show(
        context,
        serviceTitle: 'Wallet Transfer',
        recipient: '$recipientName ($recipientWalletId)',
        amount: totalDebited,
        subtotalAmount: amount,
        serviceFee: transferFee,
        narrative: narrative.isNotEmpty ? narrative : null,
        categoryLabel: 'TRANSFERS',
        transactionId: refId,
        providerName: 'PayLenze Wallet',
      );
    } else {
      _showSnack(
        walletProvider.lastTransferError ?? 'Transfer could not be completed.',
        isError: true,
      );
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.errorRed : AppColors.primaryForest,
      ),
    );
  }

  String _formatMyWalletId(String? rawPhone) {
    if (rawPhone == null || rawPhone.trim().isEmpty) return '';
    final normalized = PhoneUtils.normalize(rawPhone);
    if (normalized.startsWith('+234') && normalized.length == 14) {
      return '0${normalized.substring(4)}';
    }
    return rawPhone.trim();
  }

  String _initialsOf(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'PL';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final walletProvider = Provider.of<WalletProvider>(context);
    final authProvider = Provider.of<AuthProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = isDark ? const Color(0xFF0F1115) : const Color(0xFFF4F6F5);
    final cardColor = isDark ? const Color(0xFF161920) : Colors.white;
    final borderColor = isDark ? const Color(0xFF262B36) : Colors.grey.shade200;

    final myWalletId = _formatMyWalletId(authProvider.user?.phone);
    final recentBeneficiaries = walletProvider.beneficiaries
        .where((b) => b.bankName == 'PayLenze Wallet' || b.bankName == 'PayLenses Wallet')
        .toList();

    final parsedAmount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ?? 0.0;
    final p2pFee = walletProvider.computeP2pTransferFee(parsedAmount);
    final totalWalletDebit = parsedAmount + p2pFee;
    final canSendWallet = _walletRecipient != null &&
        _walletRecipient!.found &&
        !_walletRecipient!.isSelf &&
        _walletRecipient!.accountActive &&
        !_isLookingUpWallet &&
        !_isSending;

    return Scaffold(
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('send_money')),
        backgroundColor: isDark ? const Color(0xFF161920) : AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Balance + Own Wallet ID Header Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF004B30), Color(0xFF002B1C)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('available_balance'),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        walletProvider.isBalanceVisible
                            ? CurrencyFormatter.format(walletProvider.balance)
                            : '₦ ••••••',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (myWalletId.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                          ),
                          child: Row(
                            children: [
                              const Icon(LucideIcons.wallet, size: 15, color: AppColors.accentLime),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  context.tr('wallet_id', {'id': myWalletId}),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  Clipboard.setData(ClipboardData(text: myWalletId));
                                  _showSnack('Wallet ID copied to clipboard.');
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(LucideIcons.copy, size: 14, color: AppColors.accentLime),
                                      const SizedBox(width: 4),
                                      Text(
                                        context.tr('copy'),
                                        style: const TextStyle(
                                          color: AppColors.accentLime,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Closed-loop info strip
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF161920) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.shieldCheck,
                        size: 16,
                        color: isDark ? const Color(0xFF34D399) : AppColors.primaryForest,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr('transfer_subtitle'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Recent Wallet Recipients Carousel
                if (recentBeneficiaries.isNotEmpty) ...[
                  Text(
                    context.tr('recent_recipients'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 92,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: recentBeneficiaries.length,
                      itemBuilder: (context, index) {
                        final b = recentBeneficiaries[index];
                        return GestureDetector(
                          onTap: () => _selectBeneficiary(b),
                          child: Container(
                            margin: const EdgeInsets.only(right: 12),
                            width: 72,
                            child: Column(
                              children: [
                                CircleAvatar(
                                  radius: 26,
                                  backgroundColor:
                                      AppColors.primaryForest.withValues(alpha: isDark ? 0.35 : 0.12),
                                  child: Text(
                                    b.initials,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  b.name.split(' ').first,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                // Wallet Transfer Form Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor),
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('recipient_wallet_id'),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Enter the recipient phone number to view their account details instantly.',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _walletPhoneController,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[\d+\s-]')),
                            LengthLimitingTextInputFormatter(16),
                          ],
                          decoration: InputDecoration(
                            labelText: context.tr('recipient_wallet_id'),
                            hintText: 'e.g. 08085040146',
                            prefixIcon: const Icon(LucideIcons.smartphone),
                            suffixIcon: _isLookingUpWallet
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primaryForest,
                                      ),
                                    ),
                                  )
                                : (_walletPhoneController.text.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(LucideIcons.x, size: 16),
                                        onPressed: () {
                                          _walletPhoneController.clear();
                                          setState(() {
                                            _walletRecipient = null;
                                            _lastLookedUpPhone = null;
                                          });
                                        },
                                      )
                                    : null),
                          ),
                          validator: PhoneUtils.validate,
                        ),
                        const SizedBox(height: 12),
                        if (_walletRecipient != null)
                          _buildWalletRecipientCard(_walletRecipient!, isDark),
                        const SizedBox(height: 18),

                        // Quick Amount Chips
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [100, 500, 1000, 5000, 10000].map((amt) {
                            final active = _amountController.text.trim() == '$amt';
                            return ChoiceChip(
                              showCheckmark: false,
                              label: Text('₦$amt'),
                              selected: active,
                              selectedColor: AppColors.primaryForest,
                              labelStyle: TextStyle(
                                color: active ? Colors.white : null,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              onSelected: (_) {
                                _amountController.text = '$amt';
                                setState(() {});
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),

                        // Transfer Amount
                        TextFormField(
                          controller: _amountController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: context.tr('amount_ngn'),
                            hintText: '0.00',
                            prefixIcon: const Icon(LucideIcons.banknote),
                          ),
                          validator: (val) {
                            final amt = double.tryParse((val ?? '').replaceAll(',', '').trim());
                            if (amt == null || amt <= 0) {
                              return 'Please enter a valid amount';
                            }
                            if (amt < 10) {
                              return 'Minimum wallet transfer is ₦10.00';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),

                        // Optional Narrative
                        TextFormField(
                          controller: _narrativeController,
                          maxLength: 80,
                          decoration: InputDecoration(
                            labelText: context.tr('transfer_note_hint'),
                            hintText: 'e.g. Lunch, bill split, upkeep',
                            prefixIcon: const Icon(LucideIcons.alignLeft),
                            counterText: '',
                          ),
                        ),
                        if (parsedAmount >= 10) ...[
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF1C2029) : const Color(0xFFF3F6F4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: borderColor),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Recipient receives',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                                      ),
                                    ),
                                    Text(
                                      CurrencyFormatter.format(parsedAmount),
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      walletProvider.p2pTransferFeeMode == 'percent' && p2pFee > 0
                                          ? '${context.tr('transfer_fee')} (${walletProvider.p2pTransferFeeSummary})'
                                          : context.tr('transfer_fee'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                                      ),
                                    ),
                                    Text(
                                      p2pFee > 0 ? CurrencyFormatter.format(p2pFee) : 'Free',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: p2pFee > 0 ? null : AppColors.successGreen,
                                      ),
                                    ),
                                  ],
                                ),
                                const Divider(height: 14),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      context.tr('total_debit'),
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      CurrencyFormatter.format(totalWalletDebit),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: totalWalletDebit > walletProvider.balance
                                            ? AppColors.errorRed
                                            : (isDark ? AppColors.accentLime : AppColors.primaryForest),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),

                        // Submit Button
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton.icon(
                            onPressed:
                                canSendWallet ? () => _submitWalletTransfer(walletProvider) : null,
                            icon: _isSending
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2.2,
                                    ),
                                  )
                                : const Icon(LucideIcons.send, size: 18),
                            label: Text(
                              _isSending
                                  ? context.tr('processing_payment')
                                  : (parsedAmount > 0
                                      ? '${context.tr('send_now')} (${CurrencyFormatter.format(totalWalletDebit)})'
                                      : context.tr('send_now')),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryForest,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWalletRecipientCard(WalletRecipientPreview r, bool isDark) {
    if (!r.found) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.errorRed.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(LucideIcons.circleAlert, color: AppColors.errorRed, size: 19),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                r.message ?? context.tr('recipient_not_found'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFFFCA5A5) : AppColors.errorRed,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final blocked = r.isSelf || !r.accountActive;
    final accent = blocked
        ? (isDark ? const Color(0xFFD1A054) : AppColors.warningOrange)
        : (isDark ? const Color(0xFF34D399) : AppColors.successGreen);
    final hasAvatar = r.avatarUrl != null && r.avatarUrl!.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.32)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: accent.withValues(alpha: 0.6), width: 1.8),
              color: AppColors.primaryForest.withValues(alpha: 0.14),
            ),
            child: ClipOval(
              child: hasAvatar
                  ? CachedNetworkImage(
                      imageUrl: r.avatarUrl!,
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => Center(
                        child: Text(
                          _initialsOf(r.fullName),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : AppColors.primaryForest,
                          ),
                        ),
                      ),
                      errorWidget: (_, _, _) => Center(
                        child: Text(
                          _initialsOf(r.fullName),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : AppColors.primaryForest,
                          ),
                        ),
                      ),
                    )
                  : Center(
                      child: Text(
                        _initialsOf(r.fullName),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : AppColors.primaryForest,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        r.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isDark ? const Color(0xFFE6EAF0) : AppColors.textDark,
                        ),
                      ),
                    ),
                    if (r.kycVerified) ...[
                      const SizedBox(width: 5),
                      Icon(LucideIcons.badgeCheck, size: 16, color: accent),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Wallet ID: ${r.walletId}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  r.isSelf
                      ? context.tr('cant_transfer_self')
                      : (!r.accountActive
                          ? context.tr('error_generic')
                          : context.tr('verified_recipient')),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
