import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart' hide isSameDay;
import 'package:intl/intl.dart';
import '../../core/utils.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../../core/translations.dart';
import '../widgets/add_quest_dialog.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  CalendarFormat _calendarFormat = CalendarFormat.month;
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  PageController? _pageController;

  @override
  void initState() {
    super.initState();
    _selectedDay = _focusedDay;
  }

  List<Object> _getEventsForDay(
      DateTime day, List<Quest> quests, List<Bet> bets) {
    final events = <Object>[];

    // Quests scheduled or due on this day
    for (final quest in quests) {
      if (quest.dueDate != null && isSameDay(quest.dueDate, day)) {
        events.add(quest);
      } else if (quest.startTime != null && isSameDay(quest.startTime, day)) {
        events.add(quest);
      }
    }

    // Bets due on this day
    for (final bet in bets) {
      if (isSameDay(bet.deadline, day)) {
        events.add(bet);
      }
    }

    return events;
  }

  /// Passe à la page précédente ou suivante : un mois en format Mois, deux
  /// semaines ou une semaine selon le format affiché.
  void _changePage({required bool next}) {
    final controller = _pageController;
    if (controller == null || !controller.hasClients) return;
    const duration = Duration(milliseconds: 300);
    if (next) {
      controller.nextPage(duration: duration, curve: Curves.easeOut);
    } else {
      controller.previousPage(duration: duration, curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);
    final languageCode = ref.watch(settingsProvider).locale.languageCode;
    final quests = ref.watch(gameProvider.select((s) => s.quests));
    final bets = ref.watch(gameProvider.select((s) => s.bets));

    final selectedEvents =
        _getEventsForDay(_selectedDay ?? _focusedDay, quests, bets);
    // Sort events by time
    selectedEvents.sort((a, b) {
      DateTime? getTime(Object e) {
        if (e is Quest) return e.startTime ?? e.dueDate;
        if (e is Bet) return e.deadline;
        return null;
      }

      final timeA = getTime(a);
      final timeB = getTime(b);
      if (timeA == null && timeB == null) return 0;
      if (timeA == null) return 1;
      if (timeB == null) return -1;
      return timeA.compareTo(timeB);
    });

    final theme = Theme.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    // Hauteurs calées sur les styles de texte explicites ci-dessous : les
    // valeurs fixes de TableCalendar coupent les jours et les nombres quand
    // le texte est agrandi au maximum.
    const dowFontSize = 12.0;
    const cellFontSize = 16.0; // aujourd'hui et jour sélectionné
    const lineHeight = 1.2;
    final cellMargin = textScaler.scale(1.0) > 1.25 ? 4.0 : 6.0;
    final daysOfWeekHeight =
        (textScaler.scale(dowFontSize) * lineHeight + 8).clamp(20.0, 40.0);
    final rowHeight = (textScaler.scale(cellFontSize) * lineHeight +
            2 * cellMargin +
            8)
        .clamp(52.0, 80.0);
    final availableCalendarFormats = {
      CalendarFormat.month: t.calendarFormatMonth,
      CalendarFormat.twoWeeks: t.calendarFormatTwoWeeks,
      CalendarFormat.week: t.calendarFormatWeek,
    };
    final nextFormat = CalendarFormat.values[
        (CalendarFormat.values.indexOf(_calendarFormat) + 1) %
            CalendarFormat.values.length];

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(t.calendarPlanning),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => showAddQuestDialog(context),
          ),
        ],
      ),
      // Toute la page défile : avec un grand texte, le calendrier prend plus
      // de place et la liste des événements reste toujours accessible.
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => _changePage(next: false),
                            icon: const Icon(Icons.chevron_left),
                            tooltip: MaterialLocalizations.of(context)
                                .previousMonthTooltip,
                          ),
                          Expanded(
                            child: Text(
                              DateFormat.yMMMM(languageCode)
                                  .format(_focusedDay),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            onPressed: () => _changePage(next: true),
                            icon: const Icon(Icons.chevron_right),
                            tooltip: MaterialLocalizations.of(context)
                                .nextMonthTooltip,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      OutlinedButton(
                        onPressed: () =>
                            setState(() => _calendarFormat = nextFormat),
                        child: Text(availableCalendarFormats[nextFormat]!),
                      ),
                      const SizedBox(height: 4),
                    ],
                  ),
                ),
                TableCalendar(
                  locale: languageCode,
                  // En-tête personnalisé au-dessus : celui de TableCalendar
                  // écrase le nom du mois entre ses flèches et son bouton.
                  headerVisible: false,
                  onCalendarCreated: (controller) =>
                      _pageController = controller,
                  availableCalendarFormats: availableCalendarFormats,
                  // Le glissement vertical est laissé au défilement de la
                  // page ; le glissement horizontal change de mois.
                  availableGestures: AvailableGestures.horizontalSwipe,
                  firstDay: DateTime.utc(2020, 1, 1),
                  lastDay: DateTime.utc(2100, 12, 31),
                  focusedDay: _focusedDay,
                  calendarFormat: _calendarFormat,
                  rowHeight: rowHeight,
                  daysOfWeekHeight: daysOfWeekHeight,
                  daysOfWeekStyle: DaysOfWeekStyle(
                    weekdayStyle: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: dowFontSize,
                      height: lineHeight,
                      fontWeight: FontWeight.w500,
                    ),
                    weekendStyle: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant
                          .withValues(alpha: 0.7),
                      fontSize: dowFontSize,
                      height: lineHeight,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
                  onDaySelected: (selectedDay, focusedDay) {
                    setState(() {
                      _selectedDay = selectedDay;
                      _focusedDay = focusedDay;
                    });
                  },
                  onFormatChanged: (format) {
                    if (_calendarFormat != format) {
                      setState(() => _calendarFormat = format);
                    }
                  },
                  onPageChanged: (focusedDay) {
                    if (!isSameDay(_focusedDay, focusedDay)) {
                      setState(() => _focusedDay = focusedDay);
                    }
                  },
                  eventLoader: (day) => _getEventsForDay(day, quests, bets),
                  calendarStyle: CalendarStyle(
                    cellMargin: EdgeInsets.all(cellMargin),
                    defaultTextStyle: TextStyle(
                      color: theme.colorScheme.onSurface,
                      fontSize: 14,
                      height: lineHeight,
                    ),
                    weekendTextStyle: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 14,
                      height: lineHeight,
                    ),
                    outsideTextStyle: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant
                          .withValues(alpha: 0.5),
                      fontSize: 14,
                      height: lineHeight,
                    ),
                    todayTextStyle: const TextStyle(
                      color: Color(0xFFFAFAFA),
                      fontSize: cellFontSize,
                      height: lineHeight,
                    ),
                    selectedTextStyle: const TextStyle(
                      color: Color(0xFFFAFAFA),
                      fontSize: cellFontSize,
                      height: lineHeight,
                    ),
                    todayDecoration: BoxDecoration(
                      color: Colors.cyan.withValues(alpha: 0.5),
                      shape: BoxShape.circle,
                    ),
                    selectedDecoration: const BoxDecoration(
                      color: Colors.cyan,
                      shape: BoxShape.circle,
                    ),
                    markerDecoration: const BoxDecoration(
                      color: Colors.amber,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: Divider()),
          if (selectedEvents.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        t.noEvents,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: FilledButton.icon(
                          onPressed: () => showAddQuestDialog(context),
                          icon: const Icon(Icons.add),
                          label: Text(t.addFirstQuest),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final event = selectedEvents[index];
                  if (event is Quest) {
                    return _buildQuestTile(event, t,
                        key: ValueKey('quest_${event.id}'));
                  } else if (event is Bet) {
                    return _buildBetTile(event, t,
                        key: ValueKey('bet_${event.id}'));
                  }
                  return const SizedBox.shrink();
                },
                childCount: selectedEvents.length,
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _buildQuestTile(Quest quest, Translations t, {Key? key}) {
    final timeStr = quest.startTime != null
        ? "${DateFormat('HH:mm').format(quest.startTime!)} - ${quest.dueDate != null ? DateFormat('HH:mm').format(quest.dueDate!) : '...'}"
        : (quest.dueDate != null
            ? "${t.deadline}: ${DateFormat('HH:mm').format(quest.dueDate!)}"
            : t.allDay);

    return Card(
      key: key,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: Icon(
          quest.status == QuestStatus.completed
              ? Icons.check_circle
              : Icons.radio_button_unchecked,
          color: quest.status == QuestStatus.completed
              ? Colors.green
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        title: Text(quest.title,
            style: TextStyle(
              decoration: quest.status == QuestStatus.completed
                  ? TextDecoration.lineThrough
                  : null,
            )),
        subtitle:
            Text("$timeStr\n${t.translateCategory(quest.category.label)}"),
        isThreeLine: true,
        trailing: Text("+${quest.xpRewardValue} ${t.xpShort}",
            style: const TextStyle(
                color: Colors.cyan, fontWeight: FontWeight.bold)),
        // Un appui ouvre le détail, comme dans le journal : valider au premier
        // appui provoquait de faux clics.
        onTap: () => _showQuestDetail(quest, t),
        onLongPress: () => showAddQuestDialog(context, existingQuest: quest),
      ),
    );
  }

  void _showQuestDetail(Quest quest, Translations t) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(quest.title),
        content: Text(
            quest.description.isEmpty ? t.noDescription : quest.description),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              ref.read(gameProvider.notifier).toggleQuestStatus(quest.id);
            },
            child: Text(
                quest.status == QuestStatus.completed ? t.modify : t.confirm),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              showAddQuestDialog(context, existingQuest: quest);
            },
            child: Text(t.edit),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(t.close),
          ),
        ],
      ),
    );
  }

  Widget _buildBetTile(Bet bet, Translations t, {Key? key}) {
    return Card(
      key: key,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: Colors.amber.withValues(alpha: 0.1),
      child: ListTile(
        leading: const Icon(Icons.casino, color: Colors.amber),
        title: Text("${t.betLabel}: ${bet.title}"),
        subtitle:
            Text("${t.deadline}: ${DateFormat('HH:mm').format(bet.deadline)}"),
        trailing: Text("${bet.rewardXp} ${t.xpShort}",
            style: const TextStyle(
                color: Colors.amber, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
