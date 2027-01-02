import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/quest_templates.dart';
import '../../core/translations.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import 'add_quest_dialog.dart';

/// Crée une quête à partir d'un modèle, en réutilisant la catégorie de
/// l'utilisateur qui porte la même icône (ou la première disponible).
void createQuestFromTemplate(WidgetRef ref, QuestTemplate template) {
  final state = ref.read(gameProvider);
  if (state.categories.isEmpty) return;
  final t = ref.read(translationsProvider);
  final category = state.categories.firstWhere(
    (c) => c.iconName == template.categoryIcon,
    orElse: () => state.categories.first,
  );
  ref.read(gameProvider.notifier).addQuest(Quest(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: t.get(template.titleKey),
        description: '',
        difficulty: template.difficulty,
        category: category,
        frequency: template.frequency,
      ));
}

/// Assistant court : titre (ou suggestion), catégorie, difficulté.
Future<void> showQuickAddQuestSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _QuickAddQuestSheet(),
  );
}

class _QuickAddQuestSheet extends ConsumerStatefulWidget {
  const _QuickAddQuestSheet();

  @override
  ConsumerState<_QuickAddQuestSheet> createState() =>
      _QuickAddQuestSheetState();
}

class _QuickAddQuestSheetState extends ConsumerState<_QuickAddQuestSheet> {
  final TextEditingController _title = TextEditingController();
  int _step = 0;
  SkillCategory? _category;
  Difficulty _difficulty = Difficulty.easy;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  bool get _canContinue =>
      _step > 0 || _title.text.trim().isNotEmpty;

  void _create() {
    final state = ref.read(gameProvider);
    final category = _category ??
        (state.categories.isNotEmpty ? state.categories.first : null);
    if (category == null) return;
    ref.read(gameProvider.notifier).addQuest(Quest(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          title: _title.text.trim(),
          description: '',
          difficulty: _difficulty,
          category: category,
        ));
    Navigator.pop(context);
  }

  /// Ferme la feuille et ouvre le dialogue complet (planification,
  /// vérification auto, etc.). On garde le contexte de l'écran sous la
  /// feuille : le contexte et le « ref » de la feuille meurent dès qu'elle
  /// se ferme.
  void _openAdvancedDialog(SkillCategory category) {
    final parentContext = Navigator.of(context).context;
    Navigator.pop(context);
    showAddQuestDialog(
      parentContext,
      initialCategory: category,
      initialDifficulty: _difficulty,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);
    final categories = ref.watch(gameProvider.select((s) => s.categories));
    if (categories.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Text(t.createCategoryFirst),
      );
    }
    final category = _category ?? categories.first;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.paddingOf(context).bottom +
            20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.newQuest,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text('${_step + 1}/3',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (_step == 0) ...[
            TextField(
              controller: _title,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: t.title,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text(t.suggestions, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: kQuestTemplates.map((tpl) {
                return ActionChip(
                  label: Text(t.get(tpl.titleKey)),
                  onPressed: () => setState(() {
                    _title.text = t.get(tpl.titleKey);
                    _difficulty = tpl.difficulty;
                    _category = categories.firstWhere(
                      (c) => c.iconName == tpl.categoryIcon,
                      orElse: () => categories.first,
                    );
                  }),
                );
              }).toList(),
            ),
          ] else if (_step == 1) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: categories.map((c) {
                return ChoiceChip(
                  label: Text(t.translateCategory(c.label)),
                  selected: c.id == category.id,
                  onSelected: (_) => setState(() => _category = c),
                );
              }).toList(),
            ),
          ] else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: Difficulty.values.map((d) {
                return ChoiceChip(
                  label: Text(
                    '${t.translateDifficulty(d.name)} · +${d.xpBase} ${t.xpShort}',
                  ),
                  selected: d == _difficulty,
                  onSelected: (_) => setState(() => _difficulty = d),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.tune, size: 18),
              label: Text(t.advancedOptions),
              onPressed: () => _openAdvancedDialog(category),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              if (_step > 0)
                TextButton(
                  onPressed: () => setState(() => _step--),
                  child: Text(t.cancel),
                )
              else
                // Système complet accessible dès la première étape, à gauche
                // du bouton d'enregistrement.
                // Plus de place que le Spacer : sinon le libellé est coupé
                // dès qu'il est un peu long (« Options avancées »).
                Flexible(
                  flex: 3,
                  // Rétrécit au lieu de couper : le libellé reste lisible en
                  // entier, même avec un texte agrandi dans les réglages.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.tune, size: 18),
                      label: Text(t.advancedOptions),
                      onPressed: () => _openAdvancedDialog(category),
                    ),
                  ),
                ),
              const Spacer(flex: 1),
              FilledButton(
                onPressed: !_canContinue
                    ? null
                    : _step < 2
                        ? () => setState(() => _step++)
                        : _create,
                child: Text(_step < 2 ? t.save : t.create),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
