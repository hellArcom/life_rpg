import 'dart:math';

import '../models/game_models.dart';
import 'utils.dart';

/// Résultat d'une validation de combo quotidien.
class DailyComboResult {
  /// Nouveau nombre de jours consécutifs.
  final int comboDays;

  /// Pièces gagnées pour cette validation.
  final int coinReward;

  DailyComboResult({required this.comboDays, required this.coinReward});
}

/// Valide le combo du jour si [completedToday] atteint [dailyTarget].
///
/// Renvoie `null` si le combo est déjà validé aujourd'hui ou s'il manque des
/// quêtes. Repart à 1 après un jour manqué.
DailyComboResult? resolveDailyCombo({
  required int completedToday,
  required int comboDays,
  required DateTime? lastComboDate,
  required int dailyTarget,
  required DateTime now,
}) {
  if (completedToday < dailyTarget) return null;
  if (lastComboDate != null && isSameDay(lastComboDate, now)) return null;
  final continues =
      lastComboDate != null && daysBetweenDates(lastComboDate, now) == 1;
  final days = continues ? comboDays + 1 : 1;
  return DailyComboResult(
    comboDays: days,
    coinReward: min(20, 2 + days),
  );
}

/// Un jour complet est passé sans combo : le compteur doit repartir de zéro.
bool isComboExpired(DateTime? lastComboDate, DateTime now) =>
    lastComboDate != null && daysBetweenDates(lastComboDate, now) > 1;

/// Lundi 00:00 de la semaine contenant [date].
DateTime weekStartFor(DateTime date) =>
    DateTime(date.year, date.month, date.day - (date.weekday - 1));

/// Vrai si une quête terminée doit repasser « à faire ».
///
/// Une quête terminée sur la période en cours reste cochée ; sur une période
/// passée (jour, semaine ou mois selon la fréquence), elle repart à zéro.
/// Les quêtes uniques ne se réinitialisent jamais.
bool shouldResetCompletedQuest(
  QuestFrequency frequency,
  DateTime? lastCompleted,
  DateTime now,
) {
  switch (frequency) {
    case QuestFrequency.once:
      return false;
    case QuestFrequency.daily:
      return !(lastCompleted != null && isSameDay(lastCompleted, now));
    case QuestFrequency.weekly:
      return !(lastCompleted != null && isSameWeek(lastCompleted, now));
    case QuestFrequency.monthly:
      return !(lastCompleted != null && isSameMonth(lastCompleted, now));
  }
}

/// Vrai si [date] tombe dans la semaine de [now].
bool isSameWeek(DateTime? date, DateTime now) =>
    date != null && isSameDay(weekStartFor(date), weekStartFor(now));

/// Vrai si [date] tombe dans le mois de [now].
bool isSameMonth(DateTime? date, DateTime now) =>
    date != null && date.year == now.year && date.month == now.month;

/// Le coffre hebdomadaire doit être réinitialisé quand la semaine a changé.
bool shouldResetWeeklyChest(DateTime? weekStart, DateTime now) =>
    weekStart == null || !isSameDay(weekStart, weekStartFor(now));

/// Temps restant au format mm:ss (jamais négatif).
String formatTimerRemaining(Duration remaining) {
  final seconds = remaining.inSeconds < 0 ? 0 : remaining.inSeconds;
  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
  final secs = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$secs';
}
