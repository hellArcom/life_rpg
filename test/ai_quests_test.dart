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
      expect(hasQuestListPayload('pas de json ici'), isFalse);
      expect(hasQuestListPayload('[]'), isTrue);
      expect(hasQuestListPayload('{"quests":[]}'), isTrue);
      expect(hasQuestListPayload('Note [1]'), isFalse);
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

    test('reads translated keys and ignores unrelated brackets', () {
      const raw = 'Note [1] :\n'
          '[{"titre":"Lire","description":"Un livre",'
          '"difficulté":"difficile","catégorie":"Mental"}]';
      final result = parseQuestSuggestions(raw);
      expect(result.single.title, 'Lire');
      expect(result.single.category, 'Mental');
      expect(result.single.difficulty, Difficulty.hard);
    });

    test('reads difficulties in several languages', () {
      expect(parseAiDifficulty('difícil'), Difficulty.hard);
      expect(parseAiDifficulty('schwer'), Difficulty.hard);
      expect(parseAiDifficulty('leicht'), Difficulty.easy);
      expect(parseAiDifficulty('fácil'), Difficulty.easy);
      expect(parseAiDifficulty('legendär'), Difficulty.legendary);
      expect(parseAiDifficulty('moyen'), Difficulty.medium);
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

    test('understands translated verdicts in all supported languages', () {
      expect(parseValidationVerdict('VÁLIDO\nLo hiciste.'), AiVerdict.valid);
      expect(parseValidationVerdict('Válido\nNo hay duda.'), AiVerdict.valid);
      expect(parseValidationVerdict('GÜLTIG\nErledigt.'), AiVerdict.valid);
      expect(parseValidationVerdict('有效\n完成了'), AiVerdict.valid);
      expect(parseValidationVerdict('UNGÜLTIG\nNicht gemacht.'),
          AiVerdict.invalid);
      expect(parseValidationVerdict('REFUSED\nNo proof.'), AiVerdict.invalid);
      expect(parseValidationVerdict('Invalide\nPas fait.'), AiVerdict.invalid);
      expect(parseValidationVerdict('Verdict : VALIDE\nBravo.'),
          AiVerdict.valid);
      expect(parseValidationVerdict('1. VALIDE\n2. Tu as réussi.'),
          AiVerdict.valid);
      expect(parseValidationVerdict('Verdict :\nREFUSE\nAucune preuve.'),
          AiVerdict.invalid);
      expect(validationReason('1. VALIDE\n2. Tu as réussi.'),
          'Tu as réussi.');
    });

    test('a reason with no or non does not change the verdict', () {
      expect(parseValidationVerdict('VALIDE\nNon, tu n\'as rien oublié.'),
          AiVerdict.valid);
      expect(parseValidationVerdict('VÁLIDO\nNo hay duda, lo hiciste.'),
          AiVerdict.valid);
      expect(validationReason('VALIDE\nNo hay duda.'), 'No hay duda.');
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
      expect(prompt, contains('français'));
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
      expect(prompt, contains('VALIDE'));
      expect(prompt, contains('REFUSE'));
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
        'aiKeyDeleted', 'aiKeyDeleteFailed', 'aiKeySaveFailed',
        'aiErrorUrl', 'aiErrorModel', 'aiErrorResponse',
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
