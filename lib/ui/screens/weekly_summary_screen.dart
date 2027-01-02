import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../../core/progression.dart';
import '../../core/translations.dart';
import '../../core/utils.dart';

/// Trois chiffres de la semaine, puis un petit graphique jour par jour.
class WeeklySummaryScreen extends ConsumerWidget {
  const WeeklySummaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final gameState = ref.watch(gameProvider);
    final notifier = ref.read(gameProvider.notifier);
    final xpLog = notifier.getWeeklyXpLog();
    final totalXp = notifier.totalWeeklyXp;
    // Quêtes terminées cette semaine uniquement (pas le total à vie).
    final now = DateTime.now();
    final dayEndHour = ref.watch(settingsProvider).dayEndHour;
    final weekStart = weekStartFor(now, dayEndHour: dayEndHour);
    final logicalToday = dateOnly(now, dayEndHour: dayEndHour);
    final completedQuests = gameState.quests
        .where((q) =>
            q.status == QuestStatus.completed &&
            q.lastCompletedDate != null &&
            !dateOnly(q.lastCompletedDate!, dayEndHour: dayEndHour)
                .isBefore(weekStart))
        .length;
    // Jours où au moins une quête a donné de l'XP.
    final activeDays = xpLog.where((xp) => xp > 0).length;

    final days = [t.dayMon, t.dayTue, t.dayWed, t.dayThu, t.dayFri, t.daySat, t.daySun];
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(title: Text(t.weeklySummary)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            '${weekStart.day}/${weekStart.month} → ${logicalToday.day}/${logicalToday.month}',
            style: TextStyle(color: grey, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Number(
                    value: '$totalXp',
                    label: t.xpThisWeek,
                    color: Colors.cyan,
                    grey: grey,
                  ),
                  _divider(context),
                  _Number(
                    value: '$completedQuests',
                    label: t.questsCompletedLabel,
                    color: Colors.amber,
                    grey: grey,
                  ),
                  _divider(context),
                  _Number(
                    value: '$activeDays / 7',
                    label: t.weekActiveDays,
                    color: Colors.green,
                    grey: grey,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            t.xpPerDay,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 220,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: xpLog.isEmpty
                    ? 100
                    : xpLog
                        .reduce((a, b) => a > b ? a : b)
                        .toDouble()
                        .clamp(100, double.infinity),
                barGroups: xpLog.asMap().entries.map((e) => BarChartGroupData(
                  x: e.key,
                  barRods: [
                    BarChartRodData(
                      toY: e.value.toDouble().clamp(0, double.infinity),
                      color: Colors.cyan,
                      width: 20,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(6)),
                    )
                  ],
                )).toList(),
                titlesData: FlTitlesData(
                  leftTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= days.length) {
                          return const SizedBox.shrink();
                        }
                        return Text(days[idx],
                            style: const TextStyle(fontSize: 12));
                      },
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
                gridData: const FlGridData(show: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider(BuildContext context) => Container(
        width: 1,
        height: 40,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1),
      );
}

class _Number extends StatelessWidget {
  final String value;
  final String label;
  final Color color;
  final Color grey;

  const _Number({
    required this.value,
    required this.label,
    required this.color,
    required this.grey,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: grey),
          ),
        ],
      ),
    );
  }
}
