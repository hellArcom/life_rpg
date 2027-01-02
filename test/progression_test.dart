import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:life_rpg_dev/core/progression.dart';
import 'package:life_rpg_dev/core/utils.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  group('Joker hebdomadaire de série', () {
    test('premier jour manqué de la semaine : série conservée', () {
      final result = resolveMissedStreak(
        streak: 12,
        missedDays: 1,
        graceWeekStart: null,
        freezeDaysLeft: 2,
        now: now,
      );
      expect(result.broken, isFalse);
      expect(result.usedGrace, isTrue);
      expect(result.usedFreeze, isFalse);
      expect(result.freezeDaysLeft, 2);
      // Lundi 7 décembre 2026.
      expect(result.graceWeekStart, DateTime(2026, 12, 7));
    });

    test('deuxième jour manqué dans la même semaine : gel puis perte', () {
      final withFreeze = resolveMissedStreak(
        streak: 12,
        missedDays: 1,
        graceWeekStart: DateTime(2026, 12, 7),
        freezeDaysLeft: 1,
        now: now,
      );
      expect(withFreeze.broken, isFalse);
      expect(withFreeze.usedGrace, isFalse);
      expect(withFreeze.usedFreeze, isTrue);
      expect(withFreeze.freezeDaysLeft, 0);

      final noFreeze = resolveMissedStreak(
        streak: 12,
        missedDays: 1,
        graceWeekStart: DateTime(2026, 12, 7),
        freezeDaysLeft: 0,
        now: now,
      );
      expect(noFreeze.broken, isTrue);
      expect(noFreeze.usedGrace, isFalse);
      expect(noFreeze.usedFreeze, isFalse);
    });

    test('le joker revient la semaine suivante', () {
      final result = resolveMissedStreak(
        streak: 12,
        missedDays: 1,
        graceWeekStart: DateTime(2026, 11, 30),
        freezeDaysLeft: 0,
        now: DateTime(2026, 12, 14, 9),
      );
      expect(result.broken, isFalse);
      expect(result.usedGrace, isTrue);
      expect(result.graceWeekStart, DateTime(2026, 12, 14));
    });

    test('deux jours manqués : le joker ne suffit pas', () {
      final result = resolveMissedStreak(
        streak: 12,
        missedDays: 2,
        graceWeekStart: null,
        freezeDaysLeft: 0,
        now: now,
      );
      expect(result.broken, isTrue);
      expect(result.usedGrace, isFalse);
    });

    test('un gel sauve plusieurs jours manqués comme avant', () {
      final result = resolveMissedStreak(
        streak: 12,
        missedDays: 4,
        graceWeekStart: null,
        freezeDaysLeft: 1,
        now: now,
      );
      expect(result.broken, isFalse);
      expect(result.usedFreeze, isTrue);
      expect(result.usedGrace, isFalse);
      expect(result.freezeDaysLeft, 0);
    });

    test('série nulle ou aucun jour manqué : rien ne change', () {
      final zero = resolveMissedStreak(
        streak: 0,
        missedDays: 1,
        graceWeekStart: null,
        freezeDaysLeft: 1,
        now: now,
      );
      expect(zero.broken, isFalse);
      expect(zero.usedGrace, isFalse);
      expect(zero.freezeDaysLeft, 1);

      final none = resolveMissedStreak(
        streak: 5,
        missedDays: 0,
        graceWeekStart: DateTime(2026, 12, 7),
        freezeDaysLeft: 1,
        now: now,
      );
      expect(none.broken, isFalse);
      expect(none.usedGrace, isFalse);
      expect(none.graceWeekStart, DateTime(2026, 12, 7));
    });

    test('fin de journée décalée : le joker suit la journée de jeu', () {
      // Lundi 14 décembre à 2 h avec fin à 4 h = encore dimanche 13 (semaine du 7).
      final mondayEarly = DateTime(2026, 12, 14, 2);
      final sameWeek = resolveMissedStreak(
        streak: 5,
        missedDays: 1,
        graceWeekStart: DateTime(2026, 12, 7),
        freezeDaysLeft: 0,
        now: mondayEarly,
        dayEndHour: 4,
      );
      expect(sameWeek.broken, isTrue);
      expect(sameWeek.usedGrace, isFalse);

      final newWeek = resolveMissedStreak(
        streak: 5,
        missedDays: 1,
        graceWeekStart: DateTime(2026, 11, 30),
        freezeDaysLeft: 0,
        now: mondayEarly,
        dayEndHour: 4,
      );
      expect(newWeek.broken, isFalse);
      expect(newWeek.usedGrace, isTrue);
      expect(newWeek.graceWeekStart, DateTime(2026, 12, 7));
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
    test('UserProfile conserve le joker hebdomadaire de série', () {
      final user = UserProfile(
        uid: '1',
        pseudo: 'Héros',
        streakGraceWeekStart: DateTime(2026, 12, 7),
      );
      final restored = UserProfile.fromJson(user.toJson());
      expect(restored.streakGraceWeekStart, DateTime(2026, 12, 7));
    });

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

  group('Pénalités et joker hebdomadaire (provider)', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('life_rpg_streak');
      Hive.init(dir.path);
      await Hive.openBox('game_data');
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    GameState streakState({
      int streak = 5,
      DateTime? lastReward,
      DateTime? graceWeekStart,
      int freezeDays = 0,
    }) =>
        emptyState(
          user: UserProfile(
            uid: '1',
            pseudo: 'Héros',
            streak: streak,
            lastDailyRewardDate: lastReward,
            streakGraceWeekStart: graceWeekStart,
            streakFreezeDaysLeft: freezeDays,
            soundVolume: 0,
            hapticLevel: 0,
          ),
        );

    ProviderContainer load(GameState state) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(gameProvider.notifier)
          .importData(jsonEncode(state.toJson()));
      return container;
    }

    DateTime twoDaysAgo() {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day - 2, 12);
    }

    test('un jour manqué garde la série et enregistre le joker', () {
      final container = load(streakState(lastReward: twoDaysAgo()));
      container.read(gameProvider.notifier).checkDailyPenalties();
      final user = container.read(gameProvider).user;
      expect(user.streak, 5);
      expect(user.streakGraceWeekStart, weekStartFor(DateTime.now()));
    });

    test('un deuxième jour manqué dans la semaine casse la série', () {
      final container = load(streakState(
        lastReward: twoDaysAgo(),
        graceWeekStart: weekStartFor(DateTime.now()),
      ));
      container.read(gameProvider.notifier).checkDailyPenalties();
      expect(container.read(gameProvider).user.streak, 0);
    });

    test('le joker revient la semaine suivante', () {
      final previousWeek = DateTime.now().subtract(const Duration(days: 8));
      final container = load(streakState(
        lastReward: twoDaysAgo(),
        graceWeekStart: weekStartFor(previousWeek),
      ));
      container.read(gameProvider.notifier).checkDailyPenalties();
      final user = container.read(gameProvider).user;
      expect(user.streak, 5);
      expect(user.streakGraceWeekStart, weekStartFor(DateTime.now()));
    });

    test('récompense quotidienne : le joker est appliqué avant la série', () {
      final container = load(streakState(lastReward: twoDaysAgo()));
      container.read(gameProvider.notifier).claimDailyReward();
      final user = container.read(gameProvider).user;
      // 5 (série gardée par le joker) + 1 (récompense du jour).
      expect(user.streak, 6);
      expect(user.streakGraceWeekStart, weekStartFor(DateTime.now()));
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

  group('Fin de journée décalée (dayEndHour)', () {
    test('1 h du matin appartient encore à la veille avec un décalage de 4 h', () {
      final lateNight = DateTime(2026, 12, 12, 1, 30);
      expect(dateOnly(lateNight, dayEndHour: 4), DateTime(2026, 12, 11));
      expect(dateOnly(lateNight), DateTime(2026, 12, 12));
      expect(
        isSameDay(lateNight, DateTime(2026, 12, 11, 22), dayEndHour: 4),
        isTrue,
      );
      expect(isSameDay(lateNight, DateTime(2026, 12, 11, 22)), isFalse);
      expect(
        daysBetweenDates(
            DateTime(2026, 12, 11, 23), lateNight, dayEndHour: 4),
        0,
      );
      expect(daysBetweenDates(DateTime(2026, 12, 11, 23), lateNight), 1);
    });

    test('quête quotidienne : reset à 4 h, pas à 2 h du matin', () {
      final done = DateTime(2026, 12, 11, 22);
      expect(
        shouldResetCompletedQuest(
            QuestFrequency.daily, done, DateTime(2026, 12, 12, 2),
            dayEndHour: 4),
        isFalse,
      );
      expect(
        shouldResetCompletedQuest(
            QuestFrequency.daily, done, DateTime(2026, 12, 12, 4),
            dayEndHour: 4),
        isTrue,
      );
    });

    test('semaine : lundi 2 h avec fin à 4 h reste dans la semaine passée', () {
      // Lundi 14 décembre 2026 à 2 h → journée de jeu du dimanche 13.
      final mondayEarly = DateTime(2026, 12, 14, 2);
      expect(weekStartFor(mondayEarly, dayEndHour: 4), DateTime(2026, 12, 7));
      expect(
        shouldResetWeeklyChest(DateTime(2026, 12, 7), mondayEarly,
            dayEndHour: 4),
        isFalse,
      );
      expect(
        shouldResetWeeklyChest(
            DateTime(2026, 12, 7), DateTime(2026, 12, 14, 4),
            dayEndHour: 4),
        isTrue,
      );
    });

    test('combo : la soirée et 1 h du matin restent la même journée', () {
      expect(
        resolveDailyCombo(
          completedToday: 3,
          comboDays: 4,
          lastComboDate: DateTime(2026, 12, 11, 23),
          dailyTarget: 3,
          now: DateTime(2026, 12, 12, 1),
          dayEndHour: 4,
        ),
        isNull,
      );
      final next = resolveDailyCombo(
        completedToday: 3,
        comboDays: 4,
        lastComboDate: DateTime(2026, 12, 11, 23),
        dailyTarget: 3,
        now: DateTime(2026, 12, 12, 5),
        dayEndHour: 4,
      );
      expect(next!.comboDays, 5);
    });

    test('heure personnalisée : fin de journée à midi', () {
      final morning = DateTime(2026, 12, 12, 11, 30);
      final noon = DateTime(2026, 12, 12, 12);
      expect(dateOnly(morning, dayEndHour: 12), DateTime(2026, 12, 11));
      expect(dateOnly(noon, dayEndHour: 12), DateTime(2026, 12, 12));
      expect(
        isSameDay(morning, DateTime(2026, 12, 11, 20), dayEndHour: 12),
        isTrue,
      );
      expect(isSameDay(morning, DateTime(2026, 12, 11, 20)), isFalse);
      expect(
        daysBetweenDates(noon, DateTime(2026, 12, 13, 11), dayEndHour: 12),
        0,
      );
      expect(
        daysBetweenDates(noon, DateTime(2026, 12, 13, 12), dayEndHour: 12),
        1,
      );
    });
  });
}
