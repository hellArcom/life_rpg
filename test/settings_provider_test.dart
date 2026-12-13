import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/providers/settings_provider.dart';

void main() {
  group('Choix de la langue', () {
    test('pas encore choisi par défaut', () {
      final settings = SettingsState();
      expect(settings.languageChosen, isFalse);
      expect(supportedLanguageCodes, contains(settings.locale.languageCode));
    });

    test('une ancienne sauvegarde avec langue vaut choix fait', () {
      final settings = SettingsState.fromJson({'languageCode': 'de'});
      expect(settings.languageChosen, isTrue);
      expect(settings.locale.languageCode, 'de');
    });

    test('le choix est conservé après relecture', () {
      final chosen = SettingsState().copyWith(
        locale: const Locale('ja'),
        languageChosen: true,
      );
      final restored = SettingsState.fromJson(chosen.toJson());
      expect(restored.languageChosen, isTrue);
      expect(restored.locale.languageCode, 'ja');
    });

    test('une langue inconnue retombe sur une langue supportée', () {
      final restored = SettingsState.fromJson({'languageCode': 'xx'});
      expect(supportedLanguageCodes, contains(restored.locale.languageCode));
    });

    test('chaque langue proposée a un nom natif', () {
      for (final code in supportedLanguageCodes) {
        expect(kLanguageNames[code], isNotEmpty, reason: code);
      }
    });
  });

  group('Teinte du personnage', () {
    test('valeur conservée et bornée à 360', () {
      final restored = SettingsState.fromJson({'characterHue': 120.0});
      expect(restored.characterHue, 120.0);

      final clamped = restored.copyWith(characterHue: 420);
      expect(clamped.characterHue, 360);
      expect(SettingsState.fromJson({'characterHue': 420}).characterHue, 360);
    });
  });
}
