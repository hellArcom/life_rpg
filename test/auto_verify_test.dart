import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/auto_verify.dart';
import 'package:life_rpg_dev/core/translations.dart';
import 'package:life_rpg_dev/models/game_models.dart';

Quest _quest({
  QuestVerification verification = QuestVerification.none,
  int verifyTarget = 0,
}) {
  return Quest(
    id: 'q1',
    title: 'Marcher',
    description: '',
    difficulty: Difficulty.easy,
    category: SkillCategory(id: '1', label: 'Physique', iconName: 'fitness_center'),
    verification: verification,
    verifyTarget: verifyTarget,
  );
}

void main() {
  group('Vérification automatique', () {
    test('une cible nulle ne valide rien', () {
      expect(isVerifyTargetReached(0, 0), isFalse);
      expect(isVerifyTargetReached(500, 0), isFalse);
      expect(isVerifyTargetReached(499, 500), isFalse);
      expect(isVerifyTargetReached(500, 500), isTrue);
    });

    test('VerifyOutcome borne le ratio entre 0 et 1', () {
      expect(const VerifyOutcome(VerifyResult.progress, current: 0, target: 0).ratio,
          equals(0));
      expect(const VerifyOutcome(VerifyResult.progress, current: 50, target: 100).ratio,
          closeTo(0.5, 0.0001));
      expect(const VerifyOutcome(VerifyResult.done, current: 300, target: 100).ratio,
          equals(1));
    });

    test('seules screenTime et appStreak demandent un paquet', () {
      expect(verifyNeedsAppPackage(QuestVerification.none), isFalse);
      expect(verifyNeedsAppPackage(QuestVerification.steps), isFalse);
      expect(verifyNeedsAppPackage(QuestVerification.distance), isFalse);
      expect(verifyNeedsAppPackage(QuestVerification.screenTime), isTrue);
      expect(verifyNeedsAppPackage(QuestVerification.appStreak), isTrue);
    });

    test('isDone ne suit que VerifyResult.done', () {
      expect(const VerifyOutcome(VerifyResult.done).isDone, isTrue);
      expect(const VerifyOutcome(VerifyResult.progress).isDone, isFalse);
      expect(const VerifyOutcome(VerifyResult.needsPermission).isDone, isFalse);
      expect(const VerifyOutcome(VerifyResult.unavailable).isDone, isFalse);
    });

    test('les libellés viennent des traductions', () {
      final t = Translations(Translations.fr);
      expect(verifyTitle(QuestVerification.steps, t), t.verifySteps);
      expect(verifyTitle(QuestVerification.none, t), t.verifyNone);
      expect(verifySummary(QuestVerification.distance, 2000, t),
          contains('2000'));
      expect(verifySummary(QuestVerification.none, 0, t), t.verifyNone);
      expect(verifyProgressText(1200, 2000), '1200 / 2000');
    });

    test('chaque langue a les clés de vérification', () {
      for (final lang in Translations.allLanguages.keys) {
        final data = Translations.allLanguages[lang]!;
        for (final key in [
          'autoVerify',
          'verifyNone',
          'verifySteps',
          'verifyDistance',
          'verifyScreenTime',
          'verifyAppStreak',
          'verifyTarget',
          'verifyAppPackage',
          'verifyAppRequired',
          'verifyNow',
          'verifyNeedsPermission',
          'verifyUnavailable',
          'verifyReached',
          'verifyStop',
        ]) {
          expect(data[key], isNotNull, reason: '$key manque en $lang');
        }
      }
    });

    test('les champs de vérification survivent à la sauvegarde', () {
      final quest = _quest(
        verification: QuestVerification.appStreak,
        verifyTarget: 7,
      ).copyWith(verifyApp: 'com.duolingo');
      final restored = Quest.fromJson(quest.toJson());
      expect(restored.verification, QuestVerification.appStreak);
      expect(restored.verifyTarget, 7);
      expect(restored.verifyApp, 'com.duolingo');
    });

    test('une ancienne sauvegarde reste en validation manuelle', () {
      final legacy = _quest().toJson()
        ..remove('verification')
        ..remove('verifyTarget')
        ..remove('verifyApp');
      final restored = Quest.fromJson(legacy);
      expect(restored.verification, QuestVerification.none);
      expect(restored.verifyTarget, 0);
      expect(restored.verifyApp, isEmpty);
    });
  });
}
