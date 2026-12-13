import '../models/game_models.dart';

/// Modèle de quête proposé à l'utilisateur quand sa liste est vide.
///
/// [titleKey] est résolu par `Translations.get` : le titre suit la langue de
/// l'app. [categoryIcon] correspond à `SkillCategory.iconName` pour retrouver
/// la catégorie de l'utilisateur (qui peut l'avoir renommée).
class QuestTemplate {
  final String titleKey;
  final String categoryIcon;
  final Difficulty difficulty;
  final QuestFrequency frequency;

  const QuestTemplate({
    required this.titleKey,
    required this.categoryIcon,
    required this.difficulty,
    this.frequency = QuestFrequency.once,
  });
}

const List<QuestTemplate> kQuestTemplates = [
  QuestTemplate(
    titleKey: 'suggestWalk',
    categoryIcon: 'fitness_center',
    difficulty: Difficulty.easy,
    frequency: QuestFrequency.daily,
  ),
  QuestTemplate(
    titleKey: 'suggestWorkout',
    categoryIcon: 'fitness_center',
    difficulty: Difficulty.medium,
    frequency: QuestFrequency.daily,
  ),
  QuestTemplate(
    titleKey: 'suggestRead',
    categoryIcon: 'menu_book',
    difficulty: Difficulty.easy,
    frequency: QuestFrequency.daily,
  ),
  QuestTemplate(
    titleKey: 'suggestMeditate',
    categoryIcon: 'menu_book',
    difficulty: Difficulty.easy,
    frequency: QuestFrequency.daily,
  ),
  QuestTemplate(
    titleKey: 'suggestWater',
    categoryIcon: 'timer',
    difficulty: Difficulty.easy,
    frequency: QuestFrequency.daily,
  ),
  QuestTemplate(
    titleKey: 'suggestSleep',
    categoryIcon: 'timer',
    difficulty: Difficulty.medium,
    frequency: QuestFrequency.daily,
  ),
  QuestTemplate(
    titleKey: 'suggestCall',
    categoryIcon: 'groups',
    difficulty: Difficulty.easy,
  ),
  QuestTemplate(
    titleKey: 'suggestWrite',
    categoryIcon: 'palette',
    difficulty: Difficulty.medium,
  ),
];
