import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/translations.dart';

void main() {
  group('Notification translations', () {
    late Set<String> keys;

    setUpAll(() {
      final src = File('lib/providers/game_provider.dart').readAsStringSync();
      final re = RegExp(r"notif\(\s*'([^']+)'");
      keys = re.allMatches(src).map((m) => m.group(1)!).toSet();
    });

    test('notifications use translation keys', () {
      expect(keys, isNotEmpty);
    });

    test('every notification key exists in all languages', () {
      for (final entry in Translations.allLanguages.entries) {
        final missing = [for (final key in keys) if (!entry.value.containsKey(key)) key];
        expect(missing, isEmpty, reason: 'missing in ${entry.key}: $missing');
        final empty = [
          for (final key in keys)
            if ((entry.value[key] ?? '').trim().isEmpty) key,
        ];
        expect(empty, isEmpty, reason: 'empty in ${entry.key}: $empty');
      }
    });

    test('every language keeps the same placeholders', () {
      final token = RegExp(r'\{(\w+)\}');
      Set<String> tokensOf(String text) =>
          token.allMatches(text).map((m) => m.group(1)!).toSet();
      final fr = Translations.fr;
      for (final entry in Translations.allLanguages.entries) {
        for (final key in keys) {
          final expected = tokensOf(fr[key] ?? '');
          final actual = tokensOf(entry.value[key] ?? '');
          expect(actual, expected,
              reason: 'placeholders differ for "$key" in ${entry.key}');
        }
      }
    });

    test('no French notification text is left in game_provider', () {
      final src = File('lib/providers/game_provider.dart').readAsStringSync();
      const removed = [
        'Récompense quotidienne !',
        'Quête validée',
        'Série perdue',
        'Achat réussi !',
        'Bilan du soir !',
      ];
      for (final text in removed) {
        expect(src.contains(text), isFalse, reason: 'still hardcoded: $text');
      }
    });
  });
}
