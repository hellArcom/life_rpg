import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';

/// Un objectif est une quête qui contient des étapes (`parentId`).
void main() {
  final category = SkillCategory(id: 'sport', label: 'Sport');

  Quest buildQuest(
    String id, {
    String? parentId,
    QuestStatus status = QuestStatus.todo,
  }) =>
      Quest(
        id: id,
        title: id,
        description: '',
        difficulty: Difficulty.easy,
        category: category,
        status: status,
        parentId: parentId,
      );

  GameState stateOf(List<Quest> quests) => GameState(
        user: UserProfile(uid: '1', pseudo: 'Héros'),
        skills: [],
        quests: quests,
        rewards: [],
        categories: [category],
        bets: [],
        availableBadges: [],
      );

  test('une étape garde son objectif après un passage en JSON', () {
    final step = buildQuest('step', parentId: 'goal');
    final json = step.toJson();
    expect(json['parentId'], 'goal');
    final copy = Quest.fromJson(json);
    expect(copy.parentId, 'goal');
    expect(copy.isStep, isTrue);
  });

  test('une ancienne sauvegarde sans parentId reste une quête normale', () {
    final json = buildQuest('old').toJson()..remove('parentId');
    expect(Quest.fromJson(json).parentId, isNull);
  });

  test('clearParent détache une étape', () {
    final detached = buildQuest('step', parentId: 'goal')
        .copyWith(clearParent: true);
    expect(detached.parentId, isNull);
  });

  test('un objectif compte ses étapes', () {
    final state = stateOf([
      buildQuest('goal'),
      buildQuest('a', parentId: 'goal', status: QuestStatus.completed),
      buildQuest('b', parentId: 'goal'),
    ]);
    expect(state.isGoal('goal'), isTrue);
    expect(state.isGoal('a'), isFalse);
    expect(state.stepsOf('goal').length, 2);
    expect(state.doneStepsOf('goal'), 1);
  });
}
