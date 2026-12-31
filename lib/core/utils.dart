/// Date de la journée de jeu contenant [d].
///
/// [dayEndHour] décale la fin de journée : avec 4, une activité entre minuit
/// et 4 h du matin appartient encore à la journée précédente.
DateTime dateOnly(DateTime d, {int dayEndHour = 0}) {
  final hour = dayEndHour.clamp(0, 23);
  if (hour > 0 && d.hour < hour) {
    return DateTime(d.year, d.month, d.day - 1);
  }
  return DateTime(d.year, d.month, d.day);
}

bool isSameDay(DateTime? a, DateTime? b, {int dayEndHour = 0}) =>
    a != null &&
    b != null &&
    dateOnly(a, dayEndHour: dayEndHour) == dateOnly(b, dayEndHour: dayEndHour);

/// Nombre de jours calendaires entre [from] et [to] (positif si [to] est
/// postérieur à [from]). Le calcul passe par UTC pour ignorer les changements
/// d'heure.
int daysBetweenDates(DateTime from, DateTime to, {int dayEndHour = 0}) {
  final a = dateOnly(from, dayEndHour: dayEndHour);
  final b = dateOnly(to, dayEndHour: dayEndHour);
  return DateTime.utc(b.year, b.month, b.day)
      .difference(DateTime.utc(a.year, a.month, a.day))
      .inDays;
}

/// Heure sur deux chiffres : « 14:05 », jamais « 14:5 ».
String formatClock(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Date courte et heure : « 3/4 14:05 ».
String formatDayAndClock(DateTime d) => '${d.day}/${d.month} ${formatClock(d)}';
