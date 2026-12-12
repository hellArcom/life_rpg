import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/translations.dart';

void main() {
  group('Notification translations', () {
    late Set<String> keys;

    setUpAll(() {
      // Les clés sont prises dans le jeu et dans les notifications
      // programmées (rappels de quête, de pari, 19 h et 21 h).
      final sources = [
        'lib/providers/game_provider.dart',
        'lib/services/notification_service.dart',
      ];
      final re = RegExp(r"notif\(\s*'([^']+)'");
      keys = <String>{};
      for (final path in sources) {
        keys.addAll(
          re.allMatches(File(path).readAsStringSync()).map((m) => m.group(1)!),
        );
      }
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

    test('les rappels systeme sont traduits', () {
      for (final entry in Translations.allLanguages.entries) {
        for (final key in const [
          'questReminderTitle',
          'betReminderTitle',
          'proactiveTitle',
          'proactiveBody',
          'eveningReminderTitle',
          'eveningReminderBody',
        ]) {
          expect((entry.value[key] ?? '').trim(), isNotEmpty,
              reason: 'missing "$key" in ${entry.key}');
        }
      }
    });

    test('aucun texte francais code en dur dans notification_service', () {
      final src = File('lib/services/notification_service.dart').readAsStringSync();
      for (final text in const [
        'Rappel de quête',
        'Rappel du soir',
        "Tu n'as pas fini",
        'Bilan du soir',
        "Ta journée s'est bien passée",
      ]) {
        expect(src.contains(text), isFalse, reason: 'still hardcoded: $text');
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
