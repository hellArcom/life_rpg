import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_quests.dart';
import '../core/offline_manager.dart';
import '../models/game_models.dart';
import '../services/ai_service.dart';
import 'settings_provider.dart';

/// État de l'assistant IA : réglages, clé, requête en cours, résultats.
class AiState {
  final AiSettings settings;

  /// Vrai si une clé est enregistrée (stockage chiffré).
  final bool hasKey;
  final bool busy;
  final AiErrorKind errorKind;
  final String errorDetail;
  final int retryAfterSeconds;
  final List<AiQuestSuggestion> suggestions;
  final AiVerdict? verdict;
  final String reason;
  final String rawAnswer;
  final String? validationQuestId;

  const AiState({
    required this.settings,
    this.hasKey = false,
    this.busy = false,
    this.errorKind = AiErrorKind.none,
    this.errorDetail = '',
    this.retryAfterSeconds = 0,
    this.suggestions = const [],
    this.verdict,
    this.reason = '',
    this.rawAnswer = '',
    this.validationQuestId,
  });

  AiState copyWith({
    AiSettings? settings,
    bool? hasKey,
    bool? busy,
    AiErrorKind? errorKind,
    String? errorDetail,
    int? retryAfterSeconds,
    List<AiQuestSuggestion>? suggestions,
    AiVerdict? verdict,
    String? reason,
    String? rawAnswer,
    String? validationQuestId,
    bool clearError = false,
    bool clearValidation = false,
    bool clearSuggestions = false,
  }) {
    return AiState(
      settings: settings ?? this.settings,
      hasKey: hasKey ?? this.hasKey,
      busy: busy ?? this.busy,
      errorKind: clearError ? AiErrorKind.none : (errorKind ?? this.errorKind),
      errorDetail: clearError ? '' : (errorDetail ?? this.errorDetail),
      retryAfterSeconds:
          clearError ? 0 : (retryAfterSeconds ?? this.retryAfterSeconds),
      suggestions: clearSuggestions ? const [] : (suggestions ?? this.suggestions),
      verdict: clearValidation ? null : (verdict ?? this.verdict),
      reason: clearValidation ? '' : (reason ?? this.reason),
      rawAnswer: clearValidation ? '' : (rawAnswer ?? this.rawAnswer),
      validationQuestId:
          clearValidation ? null : (validationQuestId ?? this.validationQuestId),
    );
  }
}

class AiNotifier extends Notifier<AiState> {
  bool _disposed = false;
  int _keyRevision = 0;

  @override
  AiState build() {
    ref.onDispose(() => _disposed = true);
    final settings = AiSettings.fromJson(OfflineManager.getData('ai_settings'));
    Future.microtask(_refreshKey);
    return AiState(settings: settings);
  }

  Future<void> _refreshKey() async {
    final revision = _keyRevision;
    final key = await AiService.readKey();
    if (_disposed || revision != _keyRevision) return;
    final present = key != null && key.trim().isNotEmpty;
    if (present != state.hasKey) state = state.copyWith(hasKey: present);
  }

  /// Garde le fournisseur, l'adresse, le modèle et le rythme choisis.
  Future<void> saveSettings(AiSettings settings) async {
    state = state.copyWith(settings: settings, clearError: true);
    await AiService.saveSettings(settings);
  }

  /// Enregistre la clé. Retourne faux si le stockage sécurisé échoue.
  Future<bool> saveKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return true;
    final saved = await AiService.saveKey(trimmed);
    if (!saved) return false;
    _keyRevision++;
    if (_disposed) return true;
    state = state.copyWith(hasKey: true, clearError: true);
    return true;
  }

  /// Efface la clé. Retourne faux si le stockage sécurisé échoue.
  Future<bool> deleteKey() async {
    final cleared = await AiService.clearKey();
    if (!cleared) return false;
    _keyRevision++;
    if (_disposed) return true;
    state = state.copyWith(hasKey: false, clearError: true);
    return true;
  }

  void removeSuggestion(AiQuestSuggestion suggestion) {
    state = state.copyWith(
      suggestions: state.suggestions
          .where((s) => !identical(s, suggestion))
          .toList(),
    );
  }

  void clearValidation() => state = state.copyWith(clearValidation: true);

  /// Efface les suggestions et le verdict (changement de fournisseur).
  void clearResults() =>
      state = state.copyWith(clearSuggestions: true, clearValidation: true);

  void clearError() => state = state.copyWith(clearError: true);

  /// Demande quelques quêtes à l'IA. Aucune écriture dans le journal ici.
  Future<void> suggestQuests({
    required List<SkillCategory> categories,
    required int level,
    int count = 5,
  }) async {
    if (state.busy) return;
    final key = await AiService.readKey();
    if (_disposed || state.busy) return;
    if (key == null && AiService.keyRequired(state.settings)) {
      state = state.copyWith(
        hasKey: false,
        errorKind: AiErrorKind.notConfigured,
        errorDetail: '',
        retryAfterSeconds: 0,
      );
      return;
    }
    final language = aiLanguageName(ref.read(settingsProvider).locale.languageCode);
    state = state.copyWith(busy: true, clearError: true, clearSuggestions: true);
    final reply = await AiService.chat(
      settings: state.settings,
      apiKey: key ?? '',
      systemPrompt: aiSystemPrompt(language),
      userPrompt: buildSuggestionPrompt(
        categories: categories.map((c) => c.label).toList(),
        level: level,
        count: count,
        languageName: language,
      ),
    );
    if (_disposed) return;
    if (!reply.ok) {
      state = state.copyWith(
        busy: false,
        errorKind: reply.kind,
        errorDetail: reply.detail,
        retryAfterSeconds: reply.retryAfterSeconds,
      );
      return;
    }
    final suggestions = parseQuestSuggestions(reply.text, max: count);
    if (suggestions.isEmpty && !hasQuestListPayload(reply.text)) {
      state = state.copyWith(
        busy: false,
        errorKind: AiErrorKind.invalidResponse,
        errorDetail: '',
        retryAfterSeconds: 0,
      );
      return;
    }
    state = state.copyWith(
      busy: false,
      suggestions: suggestions,
      clearError: true,
    );
  }

  /// Vérifie une quête avec le seul texte de l'utilisateur.
  /// Aucune quête n'est validée ici : l'utilisateur confirme ensuite.
  Future<void> validateQuest(Quest quest, String userText) async {
    if (state.busy) return;
    final text = userText.trim();
    if (text.isEmpty) return;
    final key = await AiService.readKey();
    if (_disposed || state.busy) return;
    if (key == null && AiService.keyRequired(state.settings)) {
      state = state.copyWith(
        hasKey: false,
        errorKind: AiErrorKind.notConfigured,
        errorDetail: '',
        retryAfterSeconds: 0,
        clearValidation: true,
      );
      return;
    }
    final language = aiLanguageName(ref.read(settingsProvider).locale.languageCode);
    state = state.copyWith(
      busy: true,
      clearError: true,
      clearValidation: true,
      validationQuestId: quest.id,
    );
    final reply = await AiService.chat(
      settings: state.settings,
      apiKey: key ?? '',
      systemPrompt: aiSystemPrompt(language),
      userPrompt: buildValidationPrompt(
        questTitle: quest.title,
        questDescription: quest.description,
        userText: text,
        languageName: language,
      ),
    );
    if (_disposed) return;
    if (!reply.ok) {
      state = state.copyWith(
        busy: false,
        errorKind: reply.kind,
        errorDetail: reply.detail,
        retryAfterSeconds: reply.retryAfterSeconds,
        clearValidation: true,
      );
      return;
    }
    state = state.copyWith(
      busy: false,
      verdict: parseValidationVerdict(reply.text),
      reason: validationReason(reply.text),
      rawAnswer: reply.text,
      validationQuestId: quest.id,
      clearError: true,
    );
  }
}

final aiProvider = NotifierProvider<AiNotifier, AiState>(AiNotifier.new);
