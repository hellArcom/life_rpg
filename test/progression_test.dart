import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/progression.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';

void main() {
  // Vendredi 11 décembre 2026 : le lundi de cette semaine est le 7.
  final now = DateTime(2026, 12, 11, 20, 30);
  final yesterday = DateTime(2026, 12, 10, 9);
  final twoDaysAgo = DateTime(2026, 12, 9, 9);

  GameState emptyState({UserProfile? user}) => GameState(
        user: user ?? UserProfile(uid: '1', pseudo: 'Héros'),
        skills: [],
        quests: [],
        rewards: [],
        categories: [],
        bets: [],
        availableBadges: [],
      );

  group('Combo quotidien', () {
    test('aucune validation sous 3 quêtes', () {
      final result = resolveDailyCombo(
        completedToday: 2,
        comboDays: 0,
        lastComboDate: null,
        dailyTarget: 3,
        now: now,
      );
      expect(result, isNull);
    });

    test('démarre à 1 jour le premier jour', () {
      final result = resolveDailyCombo(
        completedToday: 3,
        comboDays: 0,
        lastComboDate: null,
        dailyTarget: 3,
        now: now,
      )!;
      expect(result.comboDays, 1);
      expect(result.coinReward, 3);
    });

    test('prolonge le combo de la veille', () {
      final result = resolveDailyCombo(
        completedToday: 3,
        comboDays: 4,
        lastComboDate: yesterday,
        dailyTarget: 3,
        now: now,
      )!;
      expect(result.comboDays, 5);
      expect(result.coinReward, 7);
    });

    test('ne valide pas deux fois le même jour', () {
      final result = resolveDailyCombo(
        completedToday: 5,
        comboDays: 3,
        lastComboDate: now,
        dailyTarget: 3,
        now: now,
      );
      expect(result, isNull);
    });

    test('repart à 1 après un jour manqué', () {
      final result = resolveDailyCombo(
        completedToday: 3,
        comboDays: 9,
        lastComboDate: twoDaysAgo,
        dailyTarget: 3,
        now: now,
      )!;
      expect(result.comboDays, 1);
      expect(result.coinReward, 3);
    });

    test('récompense plafonnée à 20 pièces', () {
      final result = resolveDailyCombo(
        completedToday: 3,
        comboDays: 30,
        lastComboDate: yesterday,
        dailyTarget: 3,
        now: now,
      )!;
      expect(result.coinReward, 20);
    });

    test('expire après une journée complète sans combo', () {
      expect(isComboExpired(null, now), isFalse);
      expect(isComboExpired(yesterday, now), isFalse);
      expect(isComboExpired(twoDaysAgo, now), isTrue);
    });
  });

  group('Coffre hebdomadaire', () {
    test('la semaine commence le lundi', () {
      expect(weekStartFor(now), DateTime(2026, 12, 7));
      expect(weekStartFor(DateTime(2026, 12, 13, 23, 59)), DateTime(2026, 12, 7));
      expect(weekStartFor(DateTime(2026, 12, 14, 0, 5)), DateTime(2026, 12, 14));
    });

    test('réinitialisé seulement au changement de semaine', () {
      expect(shouldResetWeeklyChest(null, now), isTrue);
      expect(shouldResetWeeklyChest(DateTime(2026, 12, 7), now), isFalse);
      expect(shouldResetWeeklyChest(DateTime(2026, 11, 30), now), isTrue);
    });
  });

  group('Minuteur de quête', () {
    test('affiche le temps restant en mm:ss', () {
      expect(formatTimerRemaining(const Duration(minutes: 5, seconds: 7)), '05:07');
      expect(formatTimerRemaining(Duration.zero), '00:00');
      expect(formatTimerRemaining(const Duration(seconds: -3)), '00:00');
      expect(formatTimerRemaining(const Duration(hours: 1, seconds: 2)), '60:02');
    });
  });

  group('Persistance de la progression', () {
    test('UserProfile conserve comboDays et lastComboDate', () {
      final user = UserProfile(
        uid: '1',
        pseudo: 'Héros',
        comboDays: 6,
        lastComboDate: now,
      );
      final restored = UserProfile.fromJson(user.toJson());
      expect(restored.comboDays, 6);
      expect(restored.lastComboDate, now);
    });

    test('GameState conserve l’état du coffre hebdomadaire', () {
      final state = emptyState().copyWith(
        weeklyChestProgress: 7,
        weeklyChestWeekStart: DateTime(2026, 12, 7),
        weeklyChestClaimed: true,
      );
      final restored = GameState.fromJson(state.toJson());
      expect(restored.weeklyChestProgress, 7);
      expect(restored.weeklyChestWeekStart, DateTime(2026, 12, 7));
      expect(restored.weeklyChestClaimed, isTrue);
    });

    test('une ancienne sauvegarde reste lisible (valeurs par défaut)', () {
      final restored = GameState.fromJson({
        'user': {'uid': '1', 'pseudo': 'Héros'},
      });
      expect(restored.user.comboDays, 0);
      expect(restored.user.lastComboDate, isNull);
      expect(restored.weeklyChestProgress, 0);
      expect(restored.weeklyChestWeekStart, isNull);
      expect(restored.weeklyChestClaimed, isFalse);
    });
  });

  group('Remise à zéro des quêtes terminées', () {
    test('quotidienne : remise à zéro le lendemain seulement', () {
      expect(
        shouldResetCompletedQuest(QuestFrequency.daily, now, now),
        isFalse,
      );
      expect(
        shouldResetCompletedQuest(QuestFrequency.daily, yesterday, now),
        isTrue,
      );
    });

    test('hebdomadaire : reste cochée dans la même semaine', () {
      // Lundi 7 décembre : même semaine que le vendredi 11.
      expect(
        shouldResetCompletedQuest(
            QuestFrequency.weekly, DateTime(2026, 12, 7, 8), now),
        isFalse,
      );
      // Dimanche 6 décembre : semaine précédente.
      expect(
        shouldResetCompletedQuest(
            QuestFrequency.weekly, DateTime(2026, 12, 6, 23), now),
        isTrue,
      );
    });

    test('mensuelle : reste cochée dans le même mois', () {
      expect(
        shouldResetCompletedQuest(
            QuestFrequency.monthly, DateTime(2026, 12, 1), now),
        isFalse,
      );
      expect(
        shouldResetCompletedQuest(
            QuestFrequency.monthly, DateTime(2026, 11, 30, 23), now),
        isTrue,
      );
    });

    test('unique : jamais remise à zéro', () {
      expect(
        shouldResetCompletedQuest(QuestFrequency.once, DateTime(2020, 1, 1), now),
        isFalse,
      );
    });
  });
}
