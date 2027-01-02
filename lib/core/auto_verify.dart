import '../models/game_models.dart';
import 'translations.dart';

/// Résultat d'une vérification automatique.
enum VerifyResult {
  /// Objectif atteint : la quête peut être validée.
  done,

  /// Objectif partiellement atteint.
  progress,

  /// L'utilisateur doit encore donner une autorisation.
  needsPermission,

  /// Capteur absent, permission refusée ou plateforme non gérée.
  unavailable,
}

/// Réponse d'une vérification, sans effet de bord.
class VerifyOutcome {
  final VerifyResult result;
  final int current;
  final int target;

  const VerifyOutcome(this.result, {this.current = 0, this.target = 0});

  bool get isDone => result == VerifyResult.done;

  /// Avancement entre 0 et 1.
  double get ratio {
    if (target <= 0) return 0;
    final value = current / target;
    return value < 0 ? 0 : (value > 1 ? 1 : value);
  }
}

/// Vrai si [current] atteint [target]. Une cible nulle ne valide rien.
bool isVerifyTargetReached(int current, int target) => target > 0 && current >= target;

/// Vrai si cette vérification a besoin du paquet d'une autre appli.
bool verifyNeedsAppPackage(QuestVerification verification) =>
    verification == QuestVerification.screenTime ||
    verification == QuestVerification.appStreak;

/// Nom lisible du capteur choisi.
String verifyTitle(QuestVerification verification, Translations t) {
  switch (verification) {
    case QuestVerification.steps:
      return t.verifySteps;
    case QuestVerification.distance:
      return t.verifyDistance;
    case QuestVerification.screenTime:
      return t.verifyScreenTime;
    case QuestVerification.appStreak:
      return t.verifyAppStreak;
    case QuestVerification.none:
      return t.verifyNone;
  }
}

/// Ligne affichée sous le titre : « GPS (mètres) • Objectif : 2000 ».
String verifySummary(QuestVerification verification, int target, Translations t) {
  final unit = verifyTitle(verification, t);
  return target > 0 ? '$unit • ${t.verifyTarget}: $target' : unit;
}

/// Avancement lisible : « 1200 / 2000 ».
String verifyProgressText(int current, int target) => '$current / $target';
