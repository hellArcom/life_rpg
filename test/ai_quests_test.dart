import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/ai_quests.dart';
import 'package:life_rpg_dev/core/translations.dart';
import 'package:life_rpg_dev/models/game_models.dart';

void main() {
  group('AI quest parsing', () {
    test('reads a plain JSON array', () {
      final raw = jsonEncode([
        {
          'title': 'Marcher 20 minutes',
          'description': 'Une marche rapide',
          'difficulty': 'easy',
          'category': 'Physique',
        },
        {'title': 'Lire 10 pages', 'difficulty': 'legendary'},
      ]);
      final result = parseQuestSuggestions(raw);
      expect(result.length, 2);
      expect(result.first.title, 'Marcher 20 minutes');
      expect(result.first.difficulty, Difficulty.easy);
      expect(result.first.category, 'Physique');
      expect(result.last.difficulty, Difficulty.legendary);
    });

    test('reads JSON inside Markdown fences and text', () {
      const raw = 'Voici mes idées :\n```json\n'
          '[{"title":"Boire 2 litres","difficulty":"moyen"}]\n```\nBon jeu !';
      final result = parseQuestSuggestions(raw);
      expect(result.length, 1);
      expect(result.single.title, 'Boire 2 litres');
      expect(result.single.difficulty, Difficulty.medium);
    });

    test('reads an object with a quests list', () {
      final raw = jsonEncode({
        'quests': [
          {'titre': 'Appeler un ami', 'difficulty': '2'},
        ],
      });
      final result = parseQuestSuggestions(raw);
      expect(result.single.title, 'Appeler un ami');
      expect(result.single.difficulty, Difficulty.medium);
    });

    test('ignores empty titles, bad input and caps the count', () {
      expect(parseQuestSuggestions(''), isEmpty);
      expect(parseQuestSuggestions('pas de json ici'), isEmpty);
      expect(
        parseQuestSuggestions('[{"title":""},{"title":"A"},{"title":"B"}]', max: 1)
            .map((s) => s.title),
        ['A'],
      );
    });

    test('accepts list content instead of a single string', () {
      final raw = jsonEncode({
        'quests': [
          {'title': 'X' * 200},
        ],
      });
      final result = parseQuestSuggestions(raw);
      expect(result.single.title.length, lessThanOrEqualTo(80));
    });
  });

  group('AI validation parsing', () {
    test('valid answer', () {
      expect(parseValidationVerdict('VALIDE\nVous avez bien couru 5 km.'),
          AiVerdict.valid);
      expect(parseValidationVerdict('Oui, c\'est fait.'), AiVerdict.valid);
    });

    test('refused answer wins over a partial valid word', () {
      expect(parseValidationVerdict('REFUSE\nRien ne le prouve.'),
          AiVerdict.invalid);
      expect(parseValidationVerdict('Non, ce n\'est pas fait.'),
          AiVerdict.invalid);
      expect(parseValidationVerdict('Impossible de vérifier.'),
          AiVerdict.invalid);
    });

    test('unknown answer is unclear', () {
      expect(parseValidationVerdict(''), AiVerdict.unclear);
      expect(parseValidationVerdict('Je ne sais pas trop.'),
          AiVerdict.unclear);
    });

    test('reason keeps the explanation only', () {
      expect(validationReason('VALIDE - 5 km courus ce matin.'),
          '5 km courus ce matin.');
      expect(validationReason('REFUSE\nAucune preuve donnée.').trim(),
          'Aucune preuve donnée.');
    });
  });

  group('AI prompts', () {
    test('suggestion prompt lists categories and count', () {
      final prompt = buildSuggestionPrompt(
        categories: const ['Physique', 'Mental'],
        level: 7,
        count: 3,
        languageName: 'français',
      );
      expect(prompt, contains('3'));
      expect(prompt, contains('Physique'));
      expect(prompt, contains('Mental'));
      expect(prompt, contains('JSON'));
    });

    test('validation prompt contains the quest and the user text', () {
      final prompt = buildValidationPrompt(
        questTitle: 'Courir 5 km',
        questDescription: 'Sortir avant 9h',
        userText: 'J\'ai couru 5,2 km',
        languageName: 'English',
      );
      expect(prompt, contains('Courir 5 km'));
      expect(prompt, contains('Sortir avant 9h'));
      expect(prompt, contains('J\'ai couru 5,2 km'));
      expect(prompt, contains('English'));
    });
  });

  group('AI translations', () {
    test('every language has the AI keys', () {
      const keys = [
        'aiAssistant', 'aiBeta', 'aiAssistantDesc', 'aiSetup', 'aiProvider',
        'aiBaseUrl', 'aiModel', 'aiApiKey', 'aiApiKeyHint', 'aiSave',
        'aiDeleteKey', 'aiKeySaved', 'aiKeyMissing', 'aiPrivacy',
        'aiRateLimit', 'aiRateNone', 'aiRate5', 'aiRate1', 'aiSuggest',
        'aiSuggestions', 'aiAdd', 'aiNoSuggestion', 'aiValidate',
        'aiValidateHint', 'aiValidatePickQuest', 'aiValidatedText',
        'aiRefusedText', 'aiUnclearText', 'aiComplete', 'aiErrorConfig',
        'aiErrorRate', 'aiErrorNetwork', 'aiErrorProvider', 'aiBusy',
      ];
      for (final entry in Translations.allLanguages.entries) {
        final missing = [
          for (final key in keys)
            if (!entry.value.containsKey(key)) key,
        ];
        expect(missing, isEmpty, reason: 'missing AI keys in ${entry.key}');
      }
    });
  });
}
