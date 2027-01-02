import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../core/auto_verify.dart';
import '../../core/translations.dart';
import '../../core/utils.dart';

/// Ouvre le dialogue d'ajout ou d'édition de quête.
///
/// Aucun `WidgetRef` n'est demandé : on lit le conteneur Riverpod depuis le
/// `context`. Un `ref` d'écran meurt quand cet écran est démonté, et le
/// dialogue survit à l'écran qui l'a ouvert (feuille rapide, par exemple).
/// L'utiliser encore levait « Bad state: Using "ref" when a widget is about
/// to or has been unmounted is unsafe » et le bouton « Créer » ne faisait
/// plus rien.
void showAddQuestDialog(
  BuildContext context, {
  SkillCategory? initialCategory,
  String? initialTitle,
  Quest? existingQuest,
  Difficulty? initialDifficulty,

  /// Objectif auquel rattacher la nouvelle quête : elle devient une étape.
  Quest? parentGoal,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final t = container.read(translationsProvider);
  final gameState = container.read(gameProvider);
  final notifier = container.read(gameProvider.notifier);
  final categories = gameState.categories;

  if (categories.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.createCategoryFirst)),
    );
    return;
  }

  // Un objectif ne peut pas devenir une étape (un seul niveau). Une étape
  // existante ne peut pas non plus être transformée en objectif.
  final hasSteps = existingQuest != null && gameState.isGoal(existingQuest.id);
  final canBeStep =
      existingQuest == null || (existingQuest.parentId == null && !hasSteps);
  final possibleGoals = canBeStep
      ? gameState.quests
          .where((q) => q.parentId == null && q.id != existingQuest?.id)
          .toList()
      : const <Quest>[];

  showDialog(
    context: context,
    builder: (context) {
      String title = existingQuest?.title ?? initialTitle ?? '';
      String description = existingQuest?.description ?? '';
      Difficulty difficulty =
          existingQuest?.difficulty ?? initialDifficulty ?? Difficulty.easy;
      SkillCategory category = existingQuest?.category ??
          initialCategory ??
          parentGoal?.category ??
          categories.first;
      // Une quête peut garder une catégorie qui n'existe plus : le menu
      // planterait, sa valeur étant absente de la liste.
      if (!categories.any((c) => c.id == category.id)) {
        category = categories.first;
      }
      QuestFrequency frequency =
          existingQuest?.frequency ?? QuestFrequency.once;
      DateTime? reminderDate = existingQuest?.reminderDate;
      DateTime? startTime = existingQuest?.startTime;
      DateTime? dueDate = existingQuest?.dueDate;
      QuestVerification verification =
          existingQuest?.verification ?? QuestVerification.none;
      int verifyTarget = existingQuest?.verifyTarget ?? 0;
      String verifyApp = existingQuest?.verifyApp ?? '';
      String? parentId = existingQuest?.parentId ?? parentGoal?.id;
      // Message d'erreur affiché dans le dialogue : un bandeau en bas d'écran
      // passait derrière le dialogue et restait illisible.
      String? formError;

      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(existingQuest == null ? t.newQuest : t.editQuest),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // En haut : le message reste visible même quand le dialogue
                // est plus haut que l'écran (le bas est coupé).
                if (formError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      formError!,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                TextFormField(
                  decoration: InputDecoration(labelText: t.title),
                  initialValue: title,
                  onChanged: (v) => title = v,
                ),
                TextFormField(
                  decoration: InputDecoration(labelText: t.description),
                  initialValue: description,
                  onChanged: (v) => description = v,
                  maxLines: 3,
                ),
                ExpansionTile(
                  title: Text(t.planningReminder,
                      style: const TextStyle(fontSize: 14)),
                  children: [
                    ListTile(
                      title: Text(t.start),
                      subtitle: Text(startTime == null
                          ? t.notDefined
                          : formatDayAndClock(startTime!)),
                      onTap: () async {
                        final date = await showDatePicker(
                            context: context,
                            initialDate: startTime ?? DateTime.now(),
                            firstDate: DateTime.now()
                                .subtract(const Duration(days: 365)),
                            lastDate: DateTime(2100));
                        if (date != null && context.mounted) {
                          final time = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(
                                  startTime ?? DateTime.now()));
                          if (time != null) {
                            setState(() => startTime = DateTime(date.year,
                                date.month, date.day, time.hour, time.minute));
                          }
                        }
                      },
                      trailing: startTime != null
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () => setState(() => startTime = null))
                          : null,
                    ),
                    ListTile(
                      title: Text(t.deadlineEnd),
                      subtitle: Text(dueDate == null
                          ? t.notDefined
                          : formatDayAndClock(dueDate!)),
                      onTap: () async {
                        final date = await showDatePicker(
                            context: context,
                            initialDate: dueDate ?? startTime ?? DateTime.now(),
                            firstDate: DateTime.now()
                                .subtract(const Duration(days: 365)),
                            lastDate: DateTime(2100));
                        if (date != null && context.mounted) {
                          final time = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(
                                  dueDate ?? startTime ?? DateTime.now()));
                          if (time != null) {
                            setState(() => dueDate = DateTime(date.year,
                                date.month, date.day, time.hour, time.minute));
                          }
                        }
                      },
                      trailing: dueDate != null
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () => setState(() => dueDate = null))
                          : null,
                    ),
                    ListTile(
                      title: Text(t.reminder),
                      subtitle: Text(reminderDate == null
                          ? t.none
                          : formatDayAndClock(reminderDate!)),
                      onTap: () async {
                        final date = await showDatePicker(
                            context: context,
                            initialDate:
                                reminderDate ?? startTime ?? DateTime.now(),
                            firstDate: DateTime.now(),
                            lastDate: DateTime(2100));
                        if (date != null && context.mounted) {
                          final time = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(
                                  reminderDate ?? startTime ?? DateTime.now()));
                          if (time != null) {
                            setState(() => reminderDate = DateTime(date.year,
                                date.month, date.day, time.hour, time.minute));
                          }
                        }
                      },
                      trailing: reminderDate != null
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () =>
                                  setState(() => reminderDate = null))
                          : null,
                    ),
                    DropdownButtonFormField<QuestFrequency>(
                      initialValue: frequency,
                      isExpanded: true,
                      items: QuestFrequency.values
                          .map((f) => DropdownMenuItem(
                              value: f,
                              child: Text(t.translateFrequency(f.name))))
                          .toList(),
                      onChanged: (v) => setState(() => frequency = v!),
                      decoration: InputDecoration(labelText: t.frequency),
                    ),
                  ],
                ),
                // Pas de PageStorageKey ici : Flutter écrit l'état ouvert/fermé
                // de la section dans le PageStorage sous cette clé, et la liste
                // déroulante du menu relit ensuite cette valeur booléenne comme
                // une position de défilement (« double? »), ce qui fait planter
                // l'écran dès qu'on choisit une valeur.
                ExpansionTile(
                  title:
                      Text(t.autoVerify, style: const TextStyle(fontSize: 14)),
                  subtitle: Text(
                    verifySummary(verification, verifyTarget, t),
                    style: const TextStyle(fontSize: 12),
                  ),
                  children: [
                    DropdownButtonFormField<QuestVerification>(
                      initialValue: verification,
                      isExpanded: true,
                      items: QuestVerification.values
                          .map((v) => DropdownMenuItem(
                                value: v,
                                child: Text(verifyTitle(v, t)),
                              ))
                          .toList(),
                      onChanged: (v) => setState(
                          () => verification = v ?? QuestVerification.none),
                      decoration: InputDecoration(labelText: t.autoVerify),
                    ),
                    if (verification != QuestVerification.none)
                      TextFormField(
                        initialValue: verifyTarget > 0 ? '$verifyTarget' : '',
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: t.verifyTarget,
                          helperText: verifyTitle(verification, t),
                        ),
                        onChanged: (v) =>
                            verifyTarget = int.tryParse(v.trim()) ?? 0,
                      ),
                    if (verifyNeedsAppPackage(verification))
                      TextFormField(
                        initialValue: verifyApp,
                        decoration: InputDecoration(
                          labelText: t.verifyAppPackage,
                          helperText: 'com.exemple.appli',
                        ),
                        onChanged: (v) => verifyApp = v.trim(),
                      ),
                  ],
                ),
                DropdownButtonFormField<Difficulty>(
                  initialValue: difficulty,
                  isExpanded: true,
                  items: Difficulty.values
                      .map((d) => DropdownMenuItem(
                          value: d, child: Text(t.translateDifficulty(d.name))))
                      .toList(),
                  onChanged: (v) => setState(() => difficulty = v!),
                  decoration: InputDecoration(labelText: t.difficulty),
                ),
                DropdownButtonFormField<SkillCategory>(
                  initialValue: category,
                  isExpanded: true,
                  items: categories
                      .map((c) => DropdownMenuItem(
                          value: c, child: Text(t.translateCategory(c.label))))
                      .toList(),
                  onChanged: (v) => setState(() => category = v!),
                  decoration: InputDecoration(labelText: t.skill),
                ),
                if (canBeStep)
                  DropdownButtonFormField<String?>(
                    initialValue: parentId,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(t.none),
                      ),
                      ...possibleGoals.map((g) => DropdownMenuItem<String?>(
                            value: g.id,
                            child: Text(
                              g.title,
                              overflow: TextOverflow.ellipsis,
                            ),
                          )),
                    ],
                    onChanged: (v) => setState(() => parentId = v),
                    decoration: InputDecoration(labelText: t.linkedGoal),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
            ElevatedButton(
              onPressed: () {
                // Une vérification auto sans objectif ne validerait jamais la
                // quête : on le dit au lieu de créer une quête bloquée.
                if (verification != QuestVerification.none &&
                    verifyTarget <= 0) {
                  setState(() => formError = t.verifyTargetRequired);
                  return;
                }
                // Temps d'écran et série lisent une autre appli : sans son
                // paquet, la vérification serait toujours indisponible.
                if (verifyNeedsAppPackage(verification) &&
                    verifyApp.trim().isEmpty) {
                  setState(() => formError = t.verifyAppRequired);
                  return;
                }
                // Un titre fait d'espaces n'est pas un titre.
                final cleanTitle = title.trim();
                if (cleanTitle.isEmpty) {
                  setState(() => formError = t.titleRequired);
                  return;
                }
                if (existingQuest == null) {
                  notifier.addQuest(Quest(
                    id: DateTime.now().toString(),
                    title: cleanTitle,
                    description: description,
                    difficulty: difficulty,
                    category: category,
                    frequency: frequency,
                    reminderDate: reminderDate,
                    startTime: startTime,
                    dueDate: dueDate,
                    verification: verification,
                    verifyTarget: verifyTarget,
                    verifyApp: verifyApp,
                    parentId: parentId,
                  ));
                } else {
                  notifier.updateQuest(existingQuest.copyWith(
                    title: cleanTitle,
                    description: description,
                    difficulty: difficulty,
                    category: category,
                    frequency: frequency,
                    reminderDate: reminderDate,
                    startTime: startTime,
                    dueDate: dueDate,
                    verification: verification,
                    verifyTarget: verifyTarget,
                    verifyApp: verifyApp,
                    parentId: parentId,
                    clearParent: parentId == null,
                  ));
                }
                Navigator.pop(context);
              },
              child: Text(existingQuest == null ? t.create : t.modify),
            ),
          ],
        ),
      );
    },
  );
}
