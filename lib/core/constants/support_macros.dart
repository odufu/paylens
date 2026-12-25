/// Reusable Customer Care canned-reply macros (quick templates).
/// Supports `{name}`, `{ticket_id}`, and `{ref}` placeholder interpolation.
class SupportMacro {
  final String label;
  final String category;
  final String body;

  const SupportMacro({
    required this.label,
    required this.category,
    required this.body,
  });

  String render({
    required String name,
    required String ticketId,
    String? reference,
  }) {
    final firstName = name.trim().isEmpty ? 'there' : name.trim().split(RegExp(r'\s+')).first;
    final ref = (reference ?? '').trim().isNotEmpty ? reference!.trim() : 'your recent transaction';
    return body
        .replaceAll('{name}', firstName)
        .replaceAll('{ticket_id}', ticketId)
        .replaceAll('{ref}', ref);
  }
}

class SupportMacros {
  static const List<SupportMacro> all = [
    SupportMacro(
      label: 'Investigating',
      category: 'general',
      body:
          'Hi {name}, thank you for contacting PayLenze Support ({ticket_id}). I am reviewing {ref} right now and will update you shortly.',
    ),
    SupportMacro(
      label: 'Requery Pending',
      category: 'pending_bill',
      body:
          'Hi {name}, I have requeried {ref} directly with the provider. It is still awaiting final network confirmation. Please allow a few minutes — we are tracking this closely and will update your ticket timeline.',
    ),
    SupportMacro(
      label: 'Requery Success',
      category: 'pending_bill',
      body:
          'Good news {name}! Our provider confirmed that {ref} succeeded. Please check your phone/meter/receipt in Transaction History. Let us know if you need anything else.',
    ),
    SupportMacro(
      label: 'Escalated Refund',
      category: 'failed_debit',
      body:
          'Hi {name}, we verified the issue on {ref}. I have escalated your ticket ({ticket_id}) to a Senior Admin for refund approval. You will be notified right here as soon as it is completed.',
    ),
    SupportMacro(
      label: 'Missing Token / PIN',
      category: 'missing_token',
      body:
          'Hi {name}, your meter token or exam e-PIN is always saved on your official receipt. Please open Transaction History → tap {ref} → Download PDF/Image. Reply here if the token is still blank so we can requery immediately.',
    ),
    SupportMacro(
      label: 'Need Info',
      category: 'general',
      body:
          'Hi {name}, to help resolve {ticket_id} faster, please confirm: (1) phone/meter/smartcard number, (2) exact amount, and (3) approximate time of payment or transfer.',
    ),
    SupportMacro(
      label: 'Bank Transfer Delay',
      category: 'wallet_funding',
      body:
          'Hi {name}, we checked your temporary Paystack transfer session ({ref}). Bank settlements can occasionally take a few minutes to reflect. Please share your bank debit alert reference or sender name if it has not credited after 10 minutes.',
    ),
    SupportMacro(
      label: 'Paystack Fee Info',
      category: 'wallet_funding',
      body:
          'Hi {name}, Paystack deducts its standard processing charge (1.5%, plus ₦100 for deposits of ₦2,500+, capped at ₦2,000) before settling deposits. Your PayLenze wallet is credited with the exact net amount received.',
    ),
    SupportMacro(
      label: 'PIN Unlocked',
      category: 'pin_security',
      body:
          'Hi {name}, after verifying your account details, I have cleared your Transaction PIN lockout. You can now retry securely. If you suspect unauthorized access, please change your password right away.',
    ),
    SupportMacro(
      label: 'BVN Tier 2 Guide',
      category: 'kyc_tier',
      body:
          'Hi {name}, to upgrade to Tier 2, open Profile → Account / Verification → complete your BVN check. Ensure your name matches your BVN record. Reply here if you see any error message.',
    ),
    SupportMacro(
      label: 'Resolved Check-In',
      category: 'general',
      body:
          'Hi {name}, we have resolved ticket {ticket_id} and updated your resolution timeline. Thank you for using PayLenze! Feel free to reopen this ticket anytime if you need further help.',
    ),
  ];
}
