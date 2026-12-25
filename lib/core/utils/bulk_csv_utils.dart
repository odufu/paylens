import 'package:mspay/core/utils/network_prefix_utils.dart';

class ParsedCsvReceiver {
  final String identifier;
  final String label;
  final String? meterType;
  final String? detectedNetwork;

  const ParsedCsvReceiver({
    required this.identifier,
    required this.label,
    this.meterType,
    this.detectedNetwork,
  });
}

class CsvParseResult {
  final List<ParsedCsvReceiver> valid;
  final int duplicateCount;
  final List<String> invalidEntries;
  final Map<String, int> networkCounts;

  const CsvParseResult({
    required this.valid,
    required this.duplicateCount,
    required this.invalidEntries,
    required this.networkCounts,
  });

  int get totalSkipped => duplicateCount + invalidEntries.length;
}

class BulkCsvUtils {
  static const _headerKeywords = {
    'phone',
    'phone number',
    'phonenumber',
    'mobile',
    'msisdn',
    'number',
    'recipient',
    'receiver',
    'identifier',
    'meter',
    'meter number',
    'meternumber',
    'smartcard',
    'iuc',
    'account',
    'customer id',
    'customerid',
    'profile id',
  };

  static String sampleCsvTemplate(String serviceType) {
    if (serviceType == 'Electricity') {
      return 'meter_number,label,meter_type\n'
          '45012345678,Head Office,prepaid\n'
          '1010101010101,Warehouse,postpaid\n';
    }
    if (serviceType == 'Cable TV') {
      return 'smartcard,label\n'
          '1029384756,Reception TV\n'
          '1212121212,CEO Lounge\n';
    }
    return 'phone,name\n'
        '08031234567,Ada (MTN)\n'
        '08021234567,Tunde (Airtel)\n'
        '08051234567,Bola (Glo)\n'
        '08091234567,Chidi (9mobile)\n';
  }

  /// Splits one CSV/TSV/semicolon-separated line respecting double quotes.
  static List<String> splitRow(String line) {
    String delimiter = ',';
    if (!line.contains(',') && line.contains('\t')) {
      delimiter = '\t';
    } else if (!line.contains(',') && line.contains(';')) {
      delimiter = ';';
    }

    final cells = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == delimiter && !inQuotes) {
        cells.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    cells.add(buf.toString().trim());
    return cells;
  }

  static bool _looksLikeHeader(List<String> cells) {
    if (cells.isEmpty) return false;
    final first = cells.first.toLowerCase().trim();
    if (_headerKeywords.contains(first)) return true;
    // Also skip headers containing no digits at all in the first cell
    if (!RegExp(r'\d').hasMatch(first) && first.length >= 2) return true;
    return false;
  }

  /// Parses raw CSV text into normalized, deduplicated bulk receivers.
  ///
  /// For `Airtime` and `Data`, any valid Nigerian carrier number is accepted
  /// when [restrictToProviderCode] is `null` or `'all'`. Pass a specific
  /// carrier code (`'mtn'`, `'airtel'`, `'glo'`, `'9mobile'`) only if you
  /// want rows from other carriers rejected during import.
  static CsvParseResult parseCsvReceivers(
    String rawCsv, {
    required String serviceType,
    String? restrictToProviderCode,
    Set<String> existingIdentifiers = const {},
  }) {
    final cleaned = rawCsv.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = cleaned.split('\n');
    final isPhoneService = serviceType == 'Airtime' || serviceType == 'Data' || serviceType == 'WAEC';
    final isElectricity = serviceType == 'Electricity';
    final isCable = serviceType == 'Cable TV';
    final filterCode = (restrictToProviderCode != null &&
            restrictToProviderCode.trim().isNotEmpty &&
            restrictToProviderCode.trim().toLowerCase() != 'all')
        ? NetworkPrefixUtils.normalizeProviderCode(restrictToProviderCode)
        : null;

    final seen = <String>{...existingIdentifiers};
    final valid = <ParsedCsvReceiver>[];
    final invalid = <String>[];
    final netCounts = <String, int>{};
    int dupCount = 0;

    bool checkedFirstNonEmpty = false;
    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      final cells = splitRow(trimmed);
      if (cells.isEmpty || cells.first.isEmpty) continue;

      if (!checkedFirstNonEmpty) {
        checkedFirstNonEmpty = true;
        if (_looksLikeHeader(cells)) continue;
      }

      final rawId = cells.first;
      final label = cells.length > 1 ? cells[1].trim() : '';
      final third = cells.length > 2 ? cells[2].trim().toLowerCase() : '';

      String identifier;
      String? detectedNet;
      String? meterType;

      if (isPhoneService) {
        identifier = NetworkPrefixUtils.toLocalNumber(rawId);
        if (identifier.length != 11 || !identifier.startsWith('0')) {
          invalid.add(rawId);
          continue;
        }
        detectedNet = NetworkPrefixUtils.detectNetworkCode(identifier);
        if (serviceType == 'Airtime' || serviceType == 'Data') {
          if (detectedNet == null) {
            invalid.add('$rawId (unknown network)');
            continue;
          }
          if (filterCode != null && detectedNet != filterCode) {
            invalid.add('$rawId (${NetworkPrefixUtils.providerDisplayName(detectedNet)})');
            continue;
          }
        }
      } else if (isElectricity) {
        identifier = rawId.replaceAll(RegExp(r'\D'), '');
        if (NetworkPrefixUtils.validateMeterNumber(identifier) != null) {
          invalid.add(rawId);
          continue;
        }
        meterType = (third == 'postpaid' || label.toLowerCase() == 'postpaid')
            ? 'postpaid'
            : 'prepaid';
      } else if (isCable) {
        identifier = rawId.replaceAll(RegExp(r'\D'), '');
        if (identifier.length < 8 || identifier.length > 14) {
          invalid.add(rawId);
          continue;
        }
      } else {
        identifier = rawId.trim();
        if (identifier.length < 3) {
          invalid.add(rawId);
          continue;
        }
      }

      if (seen.contains(identifier)) {
        dupCount++;
        continue;
      }
      seen.add(identifier);

      if (detectedNet != null) {
        netCounts[detectedNet] = (netCounts[detectedNet] ?? 0) + 1;
      }

      valid.add(ParsedCsvReceiver(
        identifier: identifier,
        label: (isElectricity && label.toLowerCase() == 'postpaid') ? '' : label,
        meterType: meterType,
        detectedNetwork: detectedNet,
      ));
    }

    return CsvParseResult(
      valid: valid,
      duplicateCount: dupCount,
      invalidEntries: invalid,
      networkCounts: netCounts,
    );
  }
}
