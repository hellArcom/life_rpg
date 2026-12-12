import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/quest_templates.dart';
import 'package:life_rpg_dev/core/translations.dart';
import 'package:life_rpg_dev/models/game_models.dart';

void main() {
  group('Quêtes suggérées', () {
    test('la liste est assez longue et sans doublon', () {
      expect(kQuestTemplates.length, greaterThanOrEqualTo(6));
      final keys = kQuestTemplates.map((t) => t.titleKey).toList();
      expect(keys.toSet().length, keys.length);
    });

    test('chaque modèle vise une catégorie existante', () {
      const defaultIcons = {
        'fitness_center', 'menu_book', 'timer', 'groups', 'palette',
      };
      for (final template in kQuestTemplates) {
        expect(defaultIcons, contains(template.categoryIcon),
            reason: template.titleKey);
        expect(template.difficulty, isA<Difficulty>());
        expect(template.frequency, isA<QuestFrequency>());
      }
    });

    test('les titres sont traduits en français et en anglais', () {
      final fr = Translations.fr;
      final en = Translations.en;
      for (final template in kQuestTemplates) {
        expect(fr[template.titleKey], isNotNull, reason: template.titleKey);
        expect(en[template.titleKey], isNotNull, reason: template.titleKey);
        expect(fr[template.titleKey], isNot(template.titleKey));
      }
    });
  });
}
