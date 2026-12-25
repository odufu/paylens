import 'package:flutter_test/flutter_test.dart';
import 'package:mspay/core/utils/bulk_csv_utils.dart';

void main() {
  group('BulkCsvUtils', () {
    test('parses mixed-network airtime/data CSV, skips header, normalizes +234, deduplicates', () {
      const csv = '''
phone,name
+2348031234567,"Ada, Sales"
08021234567,Tunde
08051234567,Bola
08091234567,Chidi
2348031234567,Duplicate Ada
invalid-row,Oops
''';
      final result = BulkCsvUtils.parseCsvReceivers(
        csv,
        serviceType: 'Airtime',
        existingIdentifiers: const {'08091234567'},
      );

      expect(result.valid.length, 3);
      expect(result.valid[0].identifier, '08031234567');
      expect(result.valid[0].label, 'Ada, Sales');
      expect(result.valid[0].detectedNetwork, 'mtn');
      expect(result.valid[1].detectedNetwork, 'airtel');
      expect(result.valid[2].detectedNetwork, 'glo');
      expect(result.duplicateCount, 2); // Chidi (existing) + Duplicate Ada
      expect(result.invalidEntries.length, 1);
      expect(result.networkCounts, {'mtn': 1, 'airtel': 1, 'glo': 1});
    });

    test('supports filtering to a single carrier when requested', () {
      const csv = '08031234567\n08021234567\n08161112222';
      final result = BulkCsvUtils.parseCsvReceivers(
        csv,
        serviceType: 'Data',
        restrictToProviderCode: 'mtn',
      );
      expect(result.valid.map((r) => r.identifier).toList(), ['08031234567', '08161112222']);
      expect(result.invalidEntries.length, 1);
    });

    test('parses electricity CSV with meter_type', () {
      const csv = 'meter,label,meter_type\n45012345678,HQ,prepaid\n1010101010101,Depot,postpaid';
      final result = BulkCsvUtils.parseCsvReceivers(csv, serviceType: 'Electricity');
      expect(result.valid.length, 2);
      expect(result.valid[0].meterType, 'prepaid');
      expect(result.valid[1].meterType, 'postpaid');
    });
  });
}
