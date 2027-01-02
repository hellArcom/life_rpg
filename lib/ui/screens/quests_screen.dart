import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auto_verify.dart';
import '../../core/progression.dart';
import '../../core/quest_templates.dart';
import '../../core/translations.dart';
import '../../core/utils.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/add_quest_dialog.dart';
import '../widgets/quick_add_quest_sheet.dart';

class QuestsScreen extends ConsumerStatefulWidget {
  const QuestsScreen({super.key});

  @override
  ConsumerState<QuestsScreen> createState() => _QuestsScreenState();
}

/// Filtres du journal.
enum QuestFilter { all, today, overdue, done }

class _QuestsScreenState extends ConsumerState<QuestsScreen> {
  Timer? _ticker;
  String _query = '';
  QuestFilter _filter = QuestFilter.all;

  @override
  void initState() {
    super.initState();
    // Rafraîchit le temps restant des minuteurs, uniquement s'il y en a.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final notifier = ref.read(gameProvider.notifier);
      if (notifier.hasActiveQuestTimers || notifier.hasActiveDistanceSession) {
        setState(() {});
      }
    });
    // Contrôle silencieux des quêtes à capteur : rien à valider, aucun blocage.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(gameProvider.notifier).runAutoVerifications();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);
    final quests = ref.watch(gameProvider.select((s) => s.quests));
    final categories = ref.watch(gameProvider.select((s) => s.categories));
    final dayEndHour = ref.watch(settingsProvider).dayEndHour;

    // Une étape ne s'affiche que dans l'onglet de son objectif : sinon elle
    // apparaît comme une quête normale alors que sa progression compte pour
    // l'objectif.
    List<Quest> inTab(Iterable<Quest> base) {
      final list = base.toList();
      final ids = list.map((q) => q.id).toSet();
      return list
          .where((q) => q.parentId == null || ids.contains(q.parentId))
          .toList();
    }

    return DefaultTabController(
      length: categories.length + 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.questJournal),
          bottom: TabBar(
            isScrollable: true,
            indicatorColor: Theme.of(context).colorScheme.primary,
            tabs: [
              Tab(text: t.all),
              Tab(text: t.daily),
              ...categories.map((cat) => Tab(text: t.translateCategory(cat.label).toUpperCase())),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                decoration: InputDecoration(
                  hintText: t.searchQuests,
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  for (final filter in QuestFilter.values) ...[
                    ChoiceChip(
                      label: Text(_filterLabel(filter, t)),
                      selected: _filter == filter,
                      onSelected: (_) => setState(() => _filter = filter),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _QuestList(
                    quests: _apply(quests, _query, _filter, dayEndHour),
                    showSuggestions: true,
                    onEdit: (q) => showAddQuestDialog(context,
                        initialCategory: q.category, existingQuest: q),
                  ),
                  _QuestList(
                    quests: _apply(
                        inTab(quests.where(
                            (q) => q.frequency == QuestFrequency.daily)),
                        _query,
                        _filter,
                        dayEndHour),
                    onEdit: (q) => showAddQuestDialog(context,
                        initialCategory: q.category, existingQuest: q),
                  ),
                  ...categories.map((cat) {
                    final categoryQuests = inTab(
                        quests.where((q) => q.category.id == cat.id));
                    return _QuestList(
                        quests: _apply(categoryQuests, _query, _filter, dayEndHour),
                        onEdit: (q) => showAddQuestDialog(context,
                            initialCategory: q.category, existingQuest: q));
                  }),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          heroTag: null,
          onPressed: () => showQuickAddQuestSheet(context, ref),
          child: const Icon(Icons.add),
        ),
      ),
    );
  }

  String _filterLabel(QuestFilter filter, Translations t) {
    switch (filter) {
      case QuestFilter.all:
        return t.all;
      case QuestFilter.today:
        return t.filterToday;
      case QuestFilter.overdue:
        return t.filterOverdue;
      case QuestFilter.done:
        return t.filterDone;
    }
  }

  /// Applique la recherche et le filtre choisi.
  List<Quest> _apply(Iterable<Quest> base, String query, QuestFilter filter,
      int dayEndHour) {
    final now = DateTime.now();
    return base.where((q) {
      if (query.isNotEmpty &&
          !q.title.toLowerCase().contains(query) &&
          !q.description.toLowerCase().contains(query)) {
        return false;
      }
      switch (filter) {
        case QuestFilter.all:
          return true;
        case QuestFilter.today:
          return q.frequency == QuestFrequency.daily ||
              isSameDay(q.dueDate, now, dayEndHour: dayEndHour) ||
              isSameDay(q.startTime, now, dayEndHour: dayEndHour) ||
              isSameDay(q.reminderDate, now, dayEndHour: dayEndHour);
        case QuestFilter.overdue:
          return q.status != QuestStatus.completed &&
              q.dueDate != null &&
              q.dueDate!.isBefore(now);
        case QuestFilter.done:
          return q.status == QuestStatus.completed;
      }
    }).toList();
  }
}

class _QuestList extends ConsumerWidget {
  final List<Quest> quests;
  final Function(Quest) onEdit;
  final bool showSuggestions;

  const _QuestList({required this.quests, required this.onEdit, this.showSuggestions = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    // Toutes les quêtes : la progression d'un objectif compte aussi les étapes
    // rangées dans un autre onglet.
    final allQuests = ref.watch(gameProvider.select((s) => s.quests));

    if (quests.isEmpty) {
      if (!showSuggestions) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t.noQuestsInCategory,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => showQuickAddQuestSheet(context, ref),
                  icon: const Icon(Icons.add),
                  label: Text(t.addFirstQuest),
                ),
              ],
            ),
          ),
        );
      }
      return const _SuggestionsPanel();
    }

    // Quêtes non terminées en haut, terminées en bas (ordre relatif conservé).
    List<Quest> sortDone(Iterable<Quest> list) => [
          ...list.where((q) => q.status != QuestStatus.completed),
          ...list.where((q) => q.status == QuestStatus.completed),
        ];

    // Les étapes viennent juste sous leur objectif. Une étape dont l'objectif
    // n'est pas dans cet onglet reste une quête normale.
    final ids = quests.map((q) => q.id).toSet();
    final topLevel = quests
        .where((q) => q.parentId == null || !ids.contains(q.parentId))
        .toList();
    final ordered = <Quest>[];
    for (final quest in sortDone(topLevel)) {
      ordered.add(quest);
      ordered.addAll(sortDone(allQuests.where((s) => s.parentId == quest.id)));
    }

    return ReorderableListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: ordered.length,
      onReorderItem: (oldIndex, newIndex) {
        final questId = ordered[oldIndex].id;
        final beforeQuestId = newIndex < ordered.length ? ordered[newIndex].id : null;
        ref.read(gameProvider.notifier).reorderQuests(questId, beforeQuestId);
      },
      itemBuilder: (context, index) {
        final quest = ordered[index];
        final steps = allQuests.where((s) => s.parentId == quest.id).toList();
        return _QuestCard(
          key: ValueKey(quest.id),
          quest: quest,
          onEdit: onEdit,
          stepCount: steps.length,
          doneStepCount: steps
              .where((s) => s.status == QuestStatus.completed)
              .length,
        );
      },
    );
  }
}

/// Liste de modèles proposés quand le journal est vide.
class _SuggestionsPanel extends ConsumerWidget {
  const _SuggestionsPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final categories = ref.watch(gameProvider.select((s) => s.categories));

    if (categories.isEmpty) {
      return Center(
        child: Text(t.createCategoryFirst,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          t.tryAQuest,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        ...kQuestTemplates.map((tpl) {
          final category = categories.firstWhere(
            (c) => c.iconName == tpl.categoryIcon,
            orElse: () => categories.first,
          );
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(_iconFor(category.iconName), color: Colors.amber),
              title: Text(t.get(tpl.titleKey)),
              subtitle: Text(
                '${t.translateCategory(category.label)} • +${tpl.difficulty.xpBase} ${t.xpShort}',
              ),
              trailing: const Icon(Icons.add_circle_outline),
              onTap: () => createQuestFromTemplate(ref, tpl),
            ),
          );
        }),
      ],
    );
  }

  IconData _iconFor(String iconName) {
    switch (iconName) {
      case 'fitness_center': return Icons.fitness_center;
      case 'menu_book': return Icons.menu_book;
      case 'timer': return Icons.timer;
      case 'groups': return Icons.groups;
      case 'palette': return Icons.palette;
      case 'bolt': return Icons.bolt;
      case 'work': return Icons.work;
      case 'school': return Icons.school;
      default: return Icons.star;
    }
  }
}

class _QuestCard extends ConsumerWidget {
  final Quest quest;
  final Function(Quest) onEdit;
  /// Nombre d'étapes de l'objectif (0 = quête normale).
  final int stepCount;
  final int doneStepCount;

  const _QuestCard({
    super.key,
    required this.quest,
    required this.onEdit,
    this.stepCount = 0,
    this.doneStepCount = 0,
  });

  IconData _getIconByName(String iconName) {
    switch (iconName) {
      case 'fitness_center': return Icons.fitness_center;
      case 'menu_book': return Icons.menu_book;
      case 'timer': return Icons.timer;
      case 'groups': return Icons.groups;
      case 'palette': return Icons.palette;
      case 'bolt': return Icons.bolt;
      case 'work': return Icons.work;
      case 'school': return Icons.school;
      default: return Icons.star;
    }
  }

  /// Lance la vérification du capteur, ou arrête le suivi GPS en cours.
  Future<void> _runVerification(BuildContext context, WidgetRef ref, Translations t) async {
    final notifier = ref.read(gameProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (notifier.hasDistanceSession(quest.id)) {
      notifier.stopDistanceSession(quest.id);
      messenger?.showSnackBar(SnackBar(content: Text(t.verifyStop)));
      return;
    }
    final outcome = await notifier.verifyQuest(quest.id);
    final String message;
    switch (outcome.result) {
      case VerifyResult.done:
        message = t.verifyReached;
      case VerifyResult.progress:
        message = outcome.target > 0
            ? verifyProgressText(outcome.current, outcome.target)
            : t.verifyDistance;
      case VerifyResult.needsPermission:
        message = t.verifyNeedsPermission;
      case VerifyResult.unavailable:
        message = t.verifyUnavailable;
    }
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Supprime la quête avec un bandeau « Annuler » au lieu d'une confirmation.
  void _deleteWithUndo(BuildContext context, WidgetRef ref, Translations t) {
    final notifier = ref.read(gameProvider.notifier);
    final index =
        ref.read(gameProvider).quests.indexWhere((q) => q.id == quest.id);
    final messenger = ScaffoldMessenger.of(context);
    notifier.deleteQuest(quest.id);
    messenger.showSnackBar(SnackBar(
      content: Text(t.questDeleted),
      action: SnackBarAction(
        label: t.undo,
        onPressed: () => notifier.restoreQuest(quest, index),
      ),
    ));
  }

  void _pickTimer(BuildContext context, WidgetRef ref, Translations t) {
    final notifier = ref.read(gameProvider.notifier);
    var minutes = 10;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          scrollable: true,
          title: Text(t.questTimer),
          content: Wrap(
            spacing: 8,
            children: [5, 10, 15, 20, 30].map((m) {
              return ChoiceChip(
                label: Text('$m ${t.minShort}'),
                selected: minutes == m,
                onSelected: (_) => setState(() => minutes = m),
              );
            }).toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(t.cancel),
            ),
            FilledButton(
              onPressed: () {
                notifier.startQuestTimer(quest.id, minutes);
                Navigator.pop(dialogContext);
              },
              child: Text(t.start),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final notifier = ref.read(gameProvider.notifier);
    final isCompleted = quest.status == QuestStatus.completed;
    final timerEnd = isCompleted ? null : notifier.questTimerEndsAt(quest.id);

    return Card(
      // Une étape est décalée : on voit tout de suite qu'elle fait partie
      // de l'objectif au-dessus.
      margin: EdgeInsets.only(bottom: 12, left: quest.isStep ? 20 : 0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: isCompleted ? Colors.green.withValues(alpha: 0.1) : null,
      child: ListTile(
        isThreeLine: true,
        onTap: () {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              scrollable: true,
              title: Text(quest.title),
              content: Text(quest.description.isEmpty ? t.noDescription : quest.description),
              actions: [
                TextButton(
                  onPressed: () {
                    final messengerContext = context;
                    _deleteWithUndo(messengerContext, ref, t);
                    Navigator.pop(context);
                  },
                  child: Text(t.delete, style: const TextStyle(color: Colors.red)),
                ),
                if (quest.verification != QuestVerification.none)
                  TextButton(
                    onPressed: () {
                      // Le messenger est lu avant la fermeture du dialogue.
                      _runVerification(context, ref, t);
                      Navigator.pop(context);
                    },
                    child: Text(
                      notifier.hasDistanceSession(quest.id)
                          ? t.verifyStop
                          : t.verifyNow,
                    ),
                  ),
                if (quest.parentId == null)
                  TextButton(
                    onPressed: () {
                      // Le contexte du menu survit à la fermeture du dialogue.
                      final navigatorContext = Navigator.of(context).context;
                      Navigator.pop(context);
                      showAddQuestDialog(navigatorContext, parentGoal: quest);
                    },
                    child: Text(t.addStep),
                  ),
                TextButton(onPressed: () { Navigator.pop(context); onEdit(quest); }, child: Text(t.modify)),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(t.close)),
              ],
            ),
          );
        },
        leading: Icon(_getIconByName(quest.category.iconName),
            color: Colors.amber, semanticLabel: quest.title),
        title: Text(
          quest.title,
          style: TextStyle(
            decoration: isCompleted ? TextDecoration.lineThrough : null,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${t.translateDifficulty(quest.difficulty.name).toUpperCase()} • +${quest.xpRewardValue} ${t.xpShort}'),
            if (stepCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                t.goalSteps(doneStepCount, stepCount),
                style: const TextStyle(color: Colors.amber, fontSize: 12),
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: doneStepCount / stepCount,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
              ),
            ],
            // Bouton visible : personne ne trouvait « Objectif lié » en bas
            // du dialogue.
            if (quest.parentId == null && stepCount == 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => showAddQuestDialog(context, parentGoal: quest),
                  icon: const Icon(Icons.account_tree_outlined, size: 16),
                  label: Text(t.breakIntoSteps,
                      style: const TextStyle(fontSize: 12)),
                ),
              ),
            if (quest.reminderDate != null)
              Text('${t.reminder}: ${quest.reminderDate!.day}/${quest.reminderDate!.month} ${formatClock(quest.reminderDate!)}', style: const TextStyle(color: Colors.blue, fontSize: 12)),
            if (timerEnd != null)
              Text(
                '${t.questTimer} : ${formatTimerRemaining(timerEnd.difference(DateTime.now()))}',
                style: const TextStyle(color: Colors.orange, fontSize: 12),
              ),
            if (quest.verification != QuestVerification.none)
              Text(
                verifySummary(quest.verification, quest.verifyTarget, t),
                style: const TextStyle(color: Colors.teal, fontSize: 12),
              ),
            if (notifier.hasDistanceSession(quest.id))
              Text(
                '${t.verifyDistance} : ${notifier.distanceProgress(quest.id).round()} / ${quest.verifyTarget}',
                style: const TextStyle(color: Colors.teal, fontSize: 12),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isCompleted)
              timerEnd != null
                  ? IconButton(
                      icon: const Icon(Icons.stop_circle_outlined, color: Colors.orange),
                      tooltip: t.cancel,
                      onPressed: () => notifier.cancelQuestTimer(quest.id),
                    )
                  : IconButton(
                      icon: const Icon(Icons.timer_outlined),
                      tooltip: t.questTimer,
                      onPressed: () => _pickTimer(context, ref, t),
                    ),
            IconButton(
              icon: Icon(
                isCompleted ? Icons.check_circle : Icons.radio_button_unchecked,
                color: isCompleted
                    ? Colors.green
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              tooltip: isCompleted ? t.modify : t.confirm,
              onPressed: () => notifier.toggleQuestStatus(quest.id),
            ),
          ],
        ),
      ),
    );
  }
}
