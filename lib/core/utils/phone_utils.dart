class PhoneUtils {
  static const String defaultCountryCode = '+234';
  static final RegExp _e164Regex = RegExp(r'^\+[1-9]\d{7,14}$');
  static final RegExp _nigeriaRegex = RegExp(r'^\+234\d{10}$');

  /// Normalizes a phone number into E.164 format (e.g. `08012345678` -> `+2348012345678`).
  static String normalize(String input, {String defaultCountryCode = defaultCountryCode}) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';

    final hasPlus = trimmed.startsWith('+');
    var digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';

    if (hasPlus) {
      // Fix common typo like +23408012345678
      if (digits.startsWith('2340') && digits.length == 14) {
        digits = '234${digits.substring(4)}';
      }
      return '+$digits';
    }

    // International 00 prefix (e.g. 002348012345678)
    if (digits.startsWith('00') && digits.length > 4) {
      digits = digits.substring(2);
      return '+$digits';
    }

    final countryDigits = defaultCountryCode.replaceAll(RegExp(r'\D'), '');

    // Already includes country code without leading '+' (e.g. 2348012345678)
    if (digits.startsWith(countryDigits)) {
      if (countryDigits == '234' && digits.startsWith('2340') && digits.length == 14) {
        digits = '234${digits.substring(4)}';
      }
      return '+$digits';
    }

    // Local Nigerian format (e.g. 08012345678 or 8012345678)
    if (countryDigits == '234') {
      if (digits.startsWith('0') && digits.length == 11) {
        return '+234${digits.substring(1)}';
      }
      if (!digits.startsWith('0') && digits.length == 10) {
        return '+234$digits';
      }
    }

    return '+$digits';
  }

  /// Returns true if [input] normalizes to a valid E.164 phone number.
  static bool isValid(String input) {
    final normalized = normalize(input);
    if (!_e164Regex.hasMatch(normalized)) return false;
    if (normalized.startsWith('+234')) {
      return _nigeriaRegex.hasMatch(normalized);
    }
    return true;
  }

  /// Returns a user-friendly validation message, or null if valid.
  static String? validate(String? input) {
    if (input == null || input.trim().isEmpty) {
      return 'Please enter your mobile phone number';
    }
    if (!isValid(input)) {
      return 'Enter a valid phone number (e.g. 08012345678 or +2348012345678)';
    }
    return null;
  }

  /// Formats a phone number for clean UI display.
  static String formatForDisplay(String input) {
    final normalized = normalize(input);
    if (normalized.isEmpty) return '';
    if (_nigeriaRegex.hasMatch(normalized)) {
      final local = normalized.substring(4);
      return '+234 ${local.substring(0, 3)} ${local.substring(3, 6)} ${local.substring(6)}';
    }
    return normalized;
  }
}
