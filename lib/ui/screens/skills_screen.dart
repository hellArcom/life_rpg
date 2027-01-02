import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/tab_request.dart';
import '../../core/translations.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../widgets/xp_bar.dart';

class SkillsScreen extends ConsumerWidget {
  const SkillsScreen({super.key});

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final skills = ref.watch(gameProvider.select((s) => s.skills));
    final quests = ref.watch(gameProvider.select((s) => s.quests));

    return Scaffold(
      appBar: AppBar(
        title: Text(t.skills),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => _showAddCategoryDialog(context, ref, t),
          ),
        ],
      ),
      body: ReorderableListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: skills.length,
        onReorderItem: (oldIndex, newIndex) {
          ref.read(gameProvider.notifier).reorderSkills(oldIndex, newIndex);
        },
        itemBuilder: (context, index) {
          final skill = skills[index];
          return Container(
            key: ValueKey(skill.category.id),
            margin: const EdgeInsets.only(bottom: 32),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Colors.amberAccent,
                      child: Icon(_getIconByName(skill.category.iconName), color: Colors.white),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.translateCategory(skill.category.label).toUpperCase(),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          Text('${t.level} ${skill.level}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: t.delete,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _confirmDeleteCategory(
                          context, ref, skill.category.id, t),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                XPBar(
                  currentXp: skill.xp,
                  level: skill.level,
                  label: '',
                ),
                ..._goalSection(context, t, skill, quests),
                const SizedBox(height: 24),
                Text(t.recentProgression, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 60,
                  child: LineChart(
                    LineChartData(
                      gridData: const FlGridData(show: false),
                      titlesData: const FlTitlesData(show: false),
                      borderData: FlBorderData(show: false),
                      lineBarsData: [
                        LineChartBarData(
                          spots: skill.xpHistory.asMap().entries.map((e) => FlSpot(e.key.toDouble(), e.value.toDouble())).toList(),
                          isCurved: true,
                          color: Theme.of(context).colorScheme.primary,
                          barWidth: 3,
                          dotData: const FlDotData(show: false),
                          belowBarData: BarAreaData(
                            show: true,
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Objectifs de cette compétence : nom, étapes faites et barre.
  ///
  /// Un tap ouvre le journal des quêtes, où les étapes se cochent. On ne les
  /// coche pas ici : un seul endroit pour valider évite les doublons.
  List<Widget> _goalSection(
    BuildContext context,
    Translations t,
    Skill skill,
    List<Quest> quests,
  ) {
    final goals = quests
        .where((q) =>
            q.parentId == null &&
            q.category.id == skill.category.id &&
            quests.any((s) => s.parentId == q.id))
        .toList();
    if (goals.isEmpty) return const [];

    return [
      const SizedBox(height: 20),
      Text(
        t.goals.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 8),
      ...goals.map((goal) {
        final steps = quests.where((s) => s.parentId == goal.id).toList();
        final done =
            steps.where((s) => s.status == QuestStatus.completed).length;
        final isDone = goal.status == QuestStatus.completed;
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => openMainTab(questsTabIndex),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isDone ? Icons.check_circle : Icons.flag_outlined,
                  size: 20,
                  color: isDone ? Colors.green : Colors.amber,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        goal.title,
                        style: TextStyle(
                          fontSize: 13,
                          decoration:
                              isDone ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: done / steps.length,
                        minHeight: 4,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        t.goalSteps(done, steps.length),
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    ];
  }

  void _confirmDeleteCategory(
      BuildContext context, WidgetRef ref, String categoryId, Translations t) {
    // Le message dit ce qui arrive aux quêtes : déplacées, ou supprimées
    // quand c'est la dernière compétence.
    final isLast = ref.read(gameProvider).categories.length <= 1;
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(t.delete),
        content: Text(isLast
            ? t.deleteCategoryWarningLast
            : t.deleteCategoryWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(t.cancel),
          ),
          TextButton(
            onPressed: () {
              ref.read(gameProvider.notifier).deleteCategory(categoryId);
              Navigator.pop(dialogContext);
            },
            child: Text(t.delete, style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showAddCategoryDialog(
      BuildContext context, WidgetRef ref, Translations t) {
    String label = '';
    String selectedIcon = 'star';
    final List<String> availableIcons = ['star', 'fitness_center', 'menu_book', 'timer', 'groups', 'palette', 'bolt', 'work', 'school'];

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          scrollable: true,
          title: Text(t.newCategory),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                decoration: InputDecoration(labelText: t.skillName),
                onChanged: (v) => label = v,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedIcon,
                isExpanded: true,
                items: availableIcons.map((icon) => DropdownMenuItem(
                  value: icon,
                  child: Row(children: [Icon(_getIconByName(icon)), const SizedBox(width: 10), Text(icon)]),
                )).toList(),
                onChanged: (v) => setState(() => selectedIcon = v!),
                decoration: InputDecoration(labelText: t.icon),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
            ElevatedButton(
              onPressed: () {
                if (label.isNotEmpty) {
                  ref.read(gameProvider.notifier).addCategory(label, selectedIcon);
                  Navigator.pop(context);
                }
              },
              child: Text(t.add),
            ),
          ],
        ),
      ),
    );
  }
}
