import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai_quests.dart';
import '../../core/translations.dart';
import '../../models/game_models.dart';
import '../../providers/ai_provider.dart';
import '../../providers/game_provider.dart';
import '../../services/ai_service.dart';

/// Réglages de l'assistant IA, suggestions de quêtes et validation par texte.
class AiScreen extends ConsumerStatefulWidget {
  const AiScreen({super.key});

  @override
  ConsumerState<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends ConsumerState<AiScreen> {
  late final TextEditingController _baseUrl;
  late final TextEditingController _model;
  late final TextEditingController _key;
  late final TextEditingController _validationText;
  String? _selectedQuestId;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(aiProvider).settings;
    _baseUrl = TextEditingController(text: settings.baseUrl);
    _model = TextEditingController(text: settings.model);
    _key = TextEditingController();
    _validationText = TextEditingController();
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _key.dispose();
    _validationText.dispose();
    super.dispose();
  }

  void _onProviderChanged(AiProvider provider, AiSettings current) {
    final defaults = AiSettings.forProvider(provider);
    final settings = AiSettings(
      provider: provider,
      baseUrl: defaults.baseUrl,
      model: defaults.model,
      minIntervalSeconds: current.minIntervalSeconds,
    );
    _baseUrl.text = settings.baseUrl;
    _model.text = settings.model;
    ref.read(aiProvider.notifier).saveSettings(settings);
  }

  Future<void> _save(AiState ai, Translations t) async {
    final notifier = ref.read(aiProvider.notifier);
    await notifier.saveSettings(AiSettings(
      provider: ai.settings.provider,
      baseUrl: _baseUrl.text.trim(),
      model: _model.text.trim(),
      minIntervalSeconds: ai.settings.minIntervalSeconds,
    ));
    final key = _key.text.trim();
    if (key.isNotEmpty) {
      await notifier.saveKey(key);
      _key.clear();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(key.isNotEmpty ? t.aiKeySaved : t.aiSave),
    ));
  }

  Future<void> _deleteKey(Translations t) async {
    await ref.read(aiProvider.notifier).deleteKey();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.aiKeyMissing)),
    );
  }

  void _addSuggestion(AiQuestSuggestion suggestion, List<SkillCategory> categories) {
    if (categories.isEmpty) return;
    final wanted = suggestion.category.trim().toLowerCase();
    final match = categories
        .where((c) => c.label.trim().toLowerCase() == wanted)
        .toList();
    final category = match.isNotEmpty ? match.first : categories.first;
    ref.read(gameProvider.notifier).addQuest(Quest(
      id: 'ai_${DateTime.now().microsecondsSinceEpoch}',
      title: suggestion.title,
      description: suggestion.description,
      difficulty: suggestion.difficulty,
      category: category,
    ));
    ref.read(aiProvider.notifier).removeSuggestion(suggestion);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${suggestion.title} • ${category.label}')),
    );
  }

  void _completeQuest(String questId) {
    ref.read(gameProvider.notifier).toggleQuestStatus(questId);
    ref.read(aiProvider.notifier).clearValidation();
    _validationText.clear();
  }

  String _errorText(Translations t, AiState ai) {
    switch (ai.errorKind) {
      case AiErrorKind.none:
        return '';
      case AiErrorKind.notConfigured:
        return t.aiErrorConfig;
      case AiErrorKind.cooldown:
        return '${t.aiErrorRate} (${ai.retryAfterSeconds}s)';
      case AiErrorKind.network:
        return t.aiErrorNetwork;
      case AiErrorKind.provider:
        return t.aiErrorProvider;
      case AiErrorKind.busy:
        return t.aiBusy;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);
    final ai = ref.watch(aiProvider);
    final categories = ref.watch(gameProvider.select((s) => s.categories));
    final quests = ref.watch(gameProvider.select((s) => s.quests));
    final level = ref.watch(gameProvider.select((s) => s.user.level));
    final openQuests = quests.where((q) => q.status != QuestStatus.completed).toList();
    final errorText = _errorText(t, ai);

    return Scaffold(
      appBar: AppBar(title: Text('${t.aiAssistant} · ${t.aiBeta}')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // Un appel peut prendre plusieurs secondes : on montre qu'il tourne.
          if (ai.busy)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(),
            ),
          _sectionHeader(t.aiSetup),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<AiProvider>(
                    initialValue: ai.settings.provider,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: t.aiProvider),
                    items: const [
                      DropdownMenuItem(
                        value: AiProvider.openAiCompatible,
                        child: Text('OpenAI compatible',
                            overflow: TextOverflow.ellipsis),
                      ),
                      DropdownMenuItem(
                        value: AiProvider.gemini,
                        child: Text('Gemini', overflow: TextOverflow.ellipsis),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) _onProviderChanged(value, ai.settings);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _baseUrl,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(labelText: t.aiBaseUrl),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _model,
                    decoration: InputDecoration(labelText: t.aiModel),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _key,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: t.aiApiKey,
                      hintText: ai.hasKey ? t.aiKeySaved : t.aiApiKeyHint,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: ai.settings.minIntervalSeconds,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: t.aiRateLimit),
                    items: [
                      DropdownMenuItem(
                          value: 0,
                          child: Text(t.aiRateNone,
                              overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(
                          value: 12,
                          child: Text(t.aiRate5,
                              overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(
                          value: 60,
                          child: Text(t.aiRate1,
                              overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      ref.read(aiProvider.notifier).saveSettings(
                            ai.settings.copyWith(minIntervalSeconds: value),
                          );
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: ai.busy ? null : () => _save(ai, t),
                          child: Text(t.aiSave),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: ai.hasKey ? () => _deleteKey(t) : null,
                        child: Text(t.aiDeleteKey),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              t.aiPrivacy,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          if (errorText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                errorText,
                style: const TextStyle(color: Colors.redAccent),
              ),
            ),
          if (ai.errorDetail.isNotEmpty)
            Text(
              ai.errorDetail,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          const SizedBox(height: 16),
          _sectionHeader(t.aiSuggest),
          FilledButton.icon(
            onPressed: ai.busy
                ? null
                : () => ref.read(aiProvider.notifier).suggestQuests(
                      categories: categories,
                      level: level,
                    ),
            icon: const Icon(Icons.auto_awesome),
            label: Text(t.aiSuggest),
          ),
          const SizedBox(height: 8),
          if (ai.busy) const Center(child: CircularProgressIndicator()),
          for (final suggestion in ai.suggestions)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  suggestion.title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${suggestion.description.isEmpty ? t.noDescription : suggestion.description}\n'
                  '${t.translateDifficulty(suggestion.difficulty.name).toUpperCase()}'
                  '${suggestion.category.isEmpty ? '' : ' • ${suggestion.category}'}',
                  style: const TextStyle(fontSize: 11),
                ),
                isThreeLine: true,
                trailing: IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: t.aiAdd,
                  onPressed: () => _addSuggestion(suggestion, categories),
                ),
              ),
            ),
          if (!ai.busy && ai.suggestions.isEmpty)
            Text(
              t.aiNoSuggestion,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          const SizedBox(height: 16),
          _sectionHeader(t.aiValidate),
          const SizedBox(height: 4),
          Text(t.aiValidateHint, style: const TextStyle(fontSize: 11)),
          const SizedBox(height: 8),
          if (openQuests.isEmpty)
            Text(t.noQuestsInCategory,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant))
          else
            DropdownButtonFormField<String>(
              initialValue: _selectedQuestId,
              isExpanded: true,
              decoration: InputDecoration(labelText: t.aiValidatePickQuest),
              items: openQuests
                  .map((q) => DropdownMenuItem(
                        value: q.id,
                        child: Text(q.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (value) => setState(() {
                _selectedQuestId = value;
                _validationText.clear();
                ref.read(aiProvider.notifier).clearValidation();
              }),
            ),
          if (openQuests.isNotEmpty) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _validationText,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: t.aiValidateHint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: ai.busy
                  ? null
                  : () async {
                      final id = _selectedQuestId;
                      if (id == null) return;
                      final quest = openQuests.where((q) => q.id == id).toList();
                      if (quest.isEmpty) return;
                      await ref
                          .read(aiProvider.notifier)
                          .validateQuest(quest.first, _validationText.text);
                    },
              child: Text(t.aiValidate),
            ),
          ],
          if (ai.verdict != null && ai.validationQuestId != null)
            Card(
              margin: const EdgeInsets.only(top: 12),
              color: ai.verdict == AiVerdict.valid
                  ? Colors.green.withValues(alpha: 0.1)
                  : Colors.orange.withValues(alpha: 0.1),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      switch (ai.verdict!) {
                        AiVerdict.valid => t.aiValidatedText,
                        AiVerdict.invalid => t.aiRefusedText,
                        AiVerdict.unclear => t.aiUnclearText,
                      },
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (ai.reason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(ai.reason, style: const TextStyle(fontSize: 12)),
                    ],
                    if (ai.verdict == AiVerdict.valid) ...[
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: () => _completeQuest(ai.validationQuestId!),
                        icon: const Icon(Icons.check),
                        label: Text(t.aiComplete),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.cyan,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}
