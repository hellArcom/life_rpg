bool isSameDay(DateTime? a, DateTime? b) =>
    a != null && b != null && a.year == b.year && a.month == b.month && a.day == b.day;

/// Date sans l'heure, pour comparer des journées calendaires.
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Nombre de jours calendaires entre [from] et [to] (positif si [to] est
/// postérieur à [from]).
int daysBetweenDates(DateTime from, DateTime to) =>
    dateOnly(to).difference(dateOnly(from)).inDays;

/// Heure sur deux chiffres : « 14:05 », jamais « 14:5 ».
String formatClock(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Date courte et heure : « 3/4 14:05 ».
String formatDayAndClock(DateTime d) => '${d.day}/${d.month} ${formatClock(d)}';
