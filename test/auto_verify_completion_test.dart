import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';

/// Une quête validée par un capteur doit être cochée et donner de l'XP, même
/// créée à l'instant : le délai anti-triche de 3 minutes ne s'applique pas.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la validation capteur coche la quête et donne l\'XP', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);
    final category = container.read(gameProvider).categories.first;

    notifier.addQuest(Quest(
      id: 'auto-1',
      title: 'Marcher',
      description: '',
      difficulty: Difficulty.easy,
      category: category,
      verification: QuestVerification.steps,
      verifyTarget: 100,
    ));

    // Création manuelle juste après : le délai anti-triche bloque.
    expect(notifier.toggleQuestStatus('auto-1'), isFalse);
    expect(container.read(gameProvider).quests.first.status, QuestStatus.todo);

    // Le capteur est la preuve : la quête est cochée et l'XP tombe.
    final xpBefore = container.read(gameProvider).user.globalXp;
    expect(notifier.toggleQuestStatus('auto-1', skipCooldown: true), isTrue);

    final after = container.read(gameProvider);
    expect(after.quests.first.status, QuestStatus.completed);
    expect(after.user.globalXp, greaterThan(xpBefore));
  });
}
