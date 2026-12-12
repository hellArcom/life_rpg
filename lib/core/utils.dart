bool isSameDay(DateTime? a, DateTime? b) =>
    a != null && b != null && a.year == b.year && a.month == b.month && a.day == b.day;

/// Date sans l'heure, pour comparer des journées calendaires.
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Nombre de jours calendaires entre [from] et [to] (positif si [to] est
/// postérieur à [from]).
int daysBetweenDates(DateTime from, DateTime to) =>
    dateOnly(to).difference(dateOnly(from)).inDays;
