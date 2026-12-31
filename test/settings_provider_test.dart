import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/app_theme.dart';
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

  group('Fin de journée', () {
    test('minuit par défaut', () {
      expect(SettingsState().dayEndHour, 0);
    });

    test('valeur conservée et bornée entre 0 et 23', () {
      final restored = SettingsState.fromJson({'dayEndHour': 4});
      expect(restored.dayEndHour, 4);
      expect(restored.toJson()['dayEndHour'], 4);
      expect(restored.copyWith(dayEndHour: 12).dayEndHour, 12);
      expect(restored.copyWith(dayEndHour: 30).dayEndHour, 23);
      expect(SettingsState.fromJson({'dayEndHour': -2}).dayEndHour, 0);
      expect(SettingsState.fromJson({'dayEndHour': 12}).dayEndHour, 12);
      expect(SettingsState.fromJson({'dayEndHour': 25}).dayEndHour, 23);
    });
  });

  group('Police dyslexie', () {
    test('désactivée par défaut et conservée', () {
      expect(SettingsState().dyslexiaMode, isFalse);
      final on = SettingsState().copyWith(dyslexiaMode: true);
      expect(on.dyslexiaMode, isTrue);
      expect(SettingsState.fromJson(on.toJson()).dyslexiaMode, isTrue);
      expect(SettingsState.fromJson({'dyslexiaMode': true}).dyslexiaMode, isTrue);
      expect(SettingsState.fromJson({}).dyslexiaMode, isFalse);
    });

    test('le thème utilise OpenDyslexic quand le mode est actif', () {
      expect(AppTheme.darkTheme().textTheme.bodyMedium?.fontFamily,
          'Montserrat');
      final dark = AppTheme.darkTheme(fontFamily: 'OpenDyslexic');
      final light = AppTheme.lightTheme(fontFamily: 'OpenDyslexic');
      final darkHc =
          AppTheme.darkThemeHighContrast(fontFamily: 'OpenDyslexic');
      final lightHc =
          AppTheme.lightThemeHighContrast(fontFamily: 'OpenDyslexic');
      for (final theme in [dark, light, darkHc, lightHc]) {
        expect(theme.textTheme.bodyMedium?.fontFamily, 'OpenDyslexic');
        expect(theme.elevatedButtonTheme.style?.textStyle
            ?.resolve(const <WidgetState>{})?.fontFamily, 'OpenDyslexic');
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
