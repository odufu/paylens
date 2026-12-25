import 'package:flutter_test/flutter_test.dart';
import 'package:mspay/core/localization/app_strings.dart';

void main() {
  group('AppStrings 4-language parity', () {
    final enKeys = AppStrings.keys;

    test('contains all major sections in English', () {
      expect(enKeys.length, greaterThan(80));
      expect(enKeys.contains('choose_language'), isTrue);
      expect(enKeys.contains('dont_show_again'), isTrue);
      expect(enKeys.contains('wallet_balance'), isTrue);
    });

    for (final code in ['ha', 'ig', 'yo']) {
      test('language "$code" provides non-empty translations for every key', () {
        for (final key in enKeys) {
          final translated = AppStrings.get(key, code: code);
          expect(translated.trim().isNotEmpty, isTrue, reason: 'Empty $code.$key');
          expect(translated, isNot(equals(key)), reason: 'Missing $code.$key');
        }
      });
    }

    test('supports parameter interpolation across languages', () {
      expect(AppStrings.get('hello_name', code: 'en', params: {'name': 'Joel'}), 'Hello, Joel');
      expect(AppStrings.get('hello_name', code: 'ha', params: {'name': 'Joel'}), 'Sannu, Joel');
      expect(AppStrings.get('hello_name', code: 'ig', params: {'name': 'Joel'}), 'Ndewo, Joel');
      expect(AppStrings.get('hello_name', code: 'yo', params: {'name': 'Joel'}), 'Báwo, Joel');
    });
  });
}
