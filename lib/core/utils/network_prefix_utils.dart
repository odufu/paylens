/// Shared Nigerian mobile prefix detector & validator for strict network-matched bulk lists.
class NetworkPrefixUtils {
  static const Map<String, List<String>> _prefixes = {
    'mtn': [
      '0702', '0703', '0704', '0706', '0707',
      '0803', '0806', '0810', '0813', '0814', '0816',
      '0903', '0906', '0913', '0916',
    ],
    'airtel': [
      '0701', '0708',
      '0802', '0808', '0812',
      '0901', '0902', '0904', '0907', '0911', '0912',
    ],
    'glo': [
      '0705',
      '0805', '0807', '0811', '0815',
      '0905', '0915',
    ],
    '9mobile': [
      '0809', '0817', '0818',
      '0908', '0909',
    ],
  };

  static const Map<String, String> displayNames = {
    'mtn': 'MTN',
    'airtel': 'Airtel',
    'glo': 'Glo',
    '9mobile': '9mobile',
  };

  /// Converts `+234803...`, `234803...`, or `803...` into local 11-digit `0803...` format.
  static String toLocalNumber(String input) {
    var digits = input.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('2340') && digits.length == 14) {
      digits = '0${digits.substring(4)}';
    } else if (digits.startsWith('234') && digits.length == 13) {
      digits = '0${digits.substring(3)}';
    } else if (!digits.startsWith('0') && digits.length == 10) {
      digits = '0$digits';
    }
    return digits;
  }

  /// Normalizes provider code aliases (e.g. `etisalat` -> `9mobile`).
  static String normalizeProviderCode(String code) {
    final lower = code.trim().toLowerCase();
    if (lower == 'etisalat') return '9mobile';
    return lower;
  }

  /// Detects Nigerian network code (`mtn`, `airtel`, `glo`, `9mobile`) from phone number.
  static String? detectNetworkCode(String input) {
    final local = toLocalNumber(input);
    if (local.length < 4) return null;
    final prefix = local.substring(0, 4);
    for (final entry in _prefixes.entries) {
      if (entry.value.contains(prefix)) return entry.key;
    }
    return null;
  }

  static String providerDisplayName(String code) {
    final normalized = normalizeProviderCode(code);
    return displayNames[normalized] ?? code.toUpperCase();
  }

  /// Returns an error message if [input] is invalid or belongs to a different mobile carrier
  /// than [expectedProviderCode]. Returns `null` when valid and matching.
  static String? validatePhoneForProvider(String input, String expectedProviderCode) {
    final local = toLocalNumber(input);
    if (local.length != 11 || !local.startsWith('0')) {
      return 'Enter a valid 11-digit Nigerian phone number (e.g. 08031234567).';
    }
    final expected = normalizeProviderCode(expectedProviderCode);
    final detected = detectNetworkCode(local);
    final expectedLabel = providerDisplayName(expected);
    if (detected == null) {
      return 'Unrecognized prefix (${local.substring(0, 4)}). Please enter a valid $expectedLabel number.';
    }
    if (detected != expected) {
      return 'This number belongs to ${providerDisplayName(detected)} (${local.substring(0, 4)}), not $expectedLabel. Only $expectedLabel numbers can be added to this list.';
    }
    return null;
  }

  /// Returns an error message if [input] is not a plausible Nigerian electricity meter number.
  static String? validateMeterNumber(String input) {
    final digits = input.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10 || digits.length > 13) {
      return 'Enter a valid meter number (10 to 13 digits).';
    }
    return null;
  }
}
