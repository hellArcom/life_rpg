import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../core/offline_manager.dart';

/// Fournisseurs gérés. « OpenAI-compatible » couvre OpenAI, Groq, OpenRouter,
/// Ollama et tout serveur qui parle le même format.
enum AiProvider { openAiCompatible, gemini }

bool _isValidBaseUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  return (scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty;
}

bool _isLocalOrPrivateHost(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '10.0.2.2') {
    return true;
  }
  final parts = h.split('.');
  if (parts.length != 4) return false;
  final numbers = <int>[];
  for (final part in parts) {
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) return false;
    numbers.add(n);
  }
  if (numbers[0] == 10) return true;
  if (numbers[0] == 192 && numbers[1] == 168) return true;
  if (numbers[0] == 172 && numbers[1] >= 16 && numbers[1] <= 31) return true;
  return false;
}

/// Retire un chemin final collé par erreur (endpoint complet au lieu de la base).
String _normalizeBaseUrl(AiProvider provider, String raw) {
  var url = raw.trim().replaceAll(RegExp(r'/+$'), '');
  if (provider == AiProvider.openAiCompatible) {
    url = url.replaceFirst(RegExp(r'/chat/completions$', caseSensitive: false), '');
  } else {
    url = url.replaceFirst(
        RegExp(r'/models/[^/]+:generateContent$', caseSensitive: false), '');
  }
  return url.replaceAll(RegExp(r'/+$'), '');
}

/// Réglages non secrets de l'assistant. La clé API n'est JAMAIS ici : elle
/// reste dans le stockage chiffré du téléphone.
class AiSettings {
  final AiProvider provider;

  /// Adresse de base de l'API (sans le chemin final).
  final String baseUrl;
  final String model;

  /// Délai minimal entre deux requêtes. 0 = pas de limite.
  final int minIntervalSeconds;

  const AiSettings({
    required this.provider,
    required this.baseUrl,
    required this.model,
    this.minIntervalSeconds = 12,
  });

  /// Valeurs par défaut d'un fournisseur.
  static AiSettings forProvider(AiProvider provider) {
    switch (provider) {
      case AiProvider.gemini:
        return const AiSettings(
          provider: AiProvider.gemini,
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
          model: 'gemini-2.5-flash',
        );
      case AiProvider.openAiCompatible:
        return const AiSettings(
          provider: AiProvider.openAiCompatible,
          baseUrl: 'https://api.openai.com/v1',
          model: 'gpt-4o-mini',
        );
    }
  }

  AiSettings copyWith({
    AiProvider? provider,
    String? baseUrl,
    String? model,
    int? minIntervalSeconds,
  }) {
    return AiSettings(
      provider: provider ?? this.provider,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      minIntervalSeconds: minIntervalSeconds ?? this.minIntervalSeconds,
    );
  }

  Map<String, dynamic> toJson() => {
    'provider': provider.name,
    'baseUrl': baseUrl,
    'model': model,
    'minIntervalSeconds': minIntervalSeconds,
  };

  /// Lecture tolérante : une valeur douteuse retombe sur le défaut.
  factory AiSettings.fromJson(dynamic raw) {
    if (raw is! Map) return AiSettings.forProvider(AiProvider.openAiCompatible);
    final provider = raw['provider'] == AiProvider.gemini.name
        ? AiProvider.gemini
        : AiProvider.openAiCompatible;
    final defaults = AiSettings.forProvider(provider);
    final rawUrl = raw['baseUrl'];
    final url = rawUrl is String && _isValidBaseUrl(rawUrl.trim())
        ? rawUrl.trim()
        : defaults.baseUrl;
    final rawModel = raw['model'];
    final model = rawModel is String && rawModel.trim().isNotEmpty
        ? rawModel.trim()
        : defaults.model;
    final rawInterval = raw['minIntervalSeconds'];
    final interval = rawInterval is num
        ? rawInterval.toInt()
        : defaults.minIntervalSeconds;
    return AiSettings(
      provider: provider,
      baseUrl: url,
      model: model,
      minIntervalSeconds: const [0, 12, 60].contains(interval) ? interval : 12,
    );
  }
}

/// Type d'échec d'une requête.
enum AiErrorKind {
  none,
  notConfigured,
  cooldown,
  network,
  provider,
  busy,
  invalidResponse,
}

/// Réponse d'un fournisseur, ou erreur lisible.
class AiReply {
  final bool ok;
  final String text;
  final AiErrorKind kind;

  /// Courte explication du fournisseur (jamais la clé).
  final String detail;
  final int retryAfterSeconds;

  const AiReply._(
    this.ok,
    this.text,
    this.kind,
    this.detail,
    this.retryAfterSeconds,
  );

  factory AiReply.success(String text) =>
      AiReply._(true, text, AiErrorKind.none, '', 0);

  factory AiReply.failure(
    AiErrorKind kind, {
    String detail = '',
    int retryAfterSeconds = 0,
  }) => AiReply._(false, '', kind, detail, retryAfterSeconds);
}

/// Appels directs au fournisseur d'IA choisi par l'utilisateur.
///
/// La clé ne quitte le téléphone que pour ce fournisseur : ce service
/// n'importe pas `ServerService` et n'envoie donc rien au serveur Life RPG.
class AiService {
  AiService._();

  static const _secureStorage = FlutterSecureStorage();
  static const _keyStorageKey = 'ai_api_key';
  static const _settingsStorageKey = 'ai_settings';
  static const Duration _timeout = Duration(seconds: 30);

  /// Client surchargeable dans les tests.
  static http.Client httpClient = http.Client();

  static DateTime? _lastRequestAt;
  static bool _inFlight = false;

  /// Remet à zéro les compteurs internes (utilisé par les tests).
  @visibleForTesting
  static void resetForTests() {
    _lastRequestAt = null;
    _inFlight = false;
  }

  /// Vrai pour une adresse locale ou privée (localhost, réseau maison).
  static bool isLocalOrPrivateHost(String host) =>
      _isLocalOrPrivateHost(host);

  /// Vrai pour un serveur local compatible OpenAI (Ollama, LM Studio...),
  /// qui n'a pas besoin de clé API.
  static bool allowsEmptyKey(AiSettings settings) {
    if (settings.provider != AiProvider.openAiCompatible) return false;
    final base = Uri.tryParse(
        _normalizeBaseUrl(settings.provider, settings.baseUrl));
    if (base == null || base.host.isEmpty) return false;
    return _isLocalOrPrivateHost(base.host);
  }

  /// Vrai si une clé est obligatoire pour ces réglages.
  static bool keyRequired(AiSettings settings) => !allowsEmptyKey(settings);

  static AiSettings loadSettings() =>
      AiSettings.fromJson(OfflineManager.getData(_settingsStorageKey));

  static Future<void> saveSettings(AiSettings settings) async {
    await OfflineManager.saveData(_settingsStorageKey, settings.toJson());
  }

  static Future<String?> readKey() async {
    try {
      final key = await _secureStorage.read(key: _keyStorageKey);
      final trimmed = key?.trim() ?? '';
      return trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  /// Enregistre la clé. Retourne faux si le stockage sécurisé échoue.
  static Future<bool> saveKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await clearKey();
      return true;
    }
    try {
      await _secureStorage.write(key: _keyStorageKey, value: trimmed);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Efface la clé. Retourne faux si le stockage sécurisé échoue.
  static Future<bool> clearKey() async {
    try {
      await _secureStorage.delete(key: _keyStorageKey);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Envoie une demande au fournisseur. Retourne toujours une [AiReply].
  static Future<AiReply> chat({
    required AiSettings settings,
    required String apiKey,
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final key = apiKey.trim();
    final baseUrl = _normalizeBaseUrl(settings.provider, settings.baseUrl);
    final base = Uri.tryParse(baseUrl);
    final scheme = base?.scheme.toLowerCase() ?? '';
    if (base == null ||
        base.host.isEmpty ||
        (scheme != 'http' && scheme != 'https')) {
      return AiReply.failure(AiErrorKind.notConfigured);
    }
    // Une adresse distante sans chiffrement enverrait la clé en clair.
    if (scheme == 'http' && !_isLocalOrPrivateHost(base.host)) {
      return AiReply.failure(AiErrorKind.notConfigured);
    }
    final localWithoutKey =
        settings.provider == AiProvider.openAiCompatible &&
            _isLocalOrPrivateHost(base.host);
    if (key.isEmpty && !localWithoutKey) {
      return AiReply.failure(AiErrorKind.notConfigured);
    }
    if (settings.model.trim().isEmpty) {
      return AiReply.failure(AiErrorKind.notConfigured);
    }

    if (settings.minIntervalSeconds > 0) {
      final last = _lastRequestAt;
      if (last != null) {
        final elapsed = DateTime.now().difference(last).inSeconds;
        final remaining = settings.minIntervalSeconds - elapsed;
        if (remaining > 0) {
          return AiReply.failure(AiErrorKind.cooldown, retryAfterSeconds: remaining);
        }
      }
    }
    if (_inFlight) return AiReply.failure(AiErrorKind.busy);

    _inFlight = true;
    _lastRequestAt = DateTime.now();
    try {
      final http.Response response;
      switch (settings.provider) {
        case AiProvider.gemini:
          response = await httpClient
              .post(
                Uri.parse(
                  '$baseUrl/models/${Uri.encodeComponent(settings.model)}:generateContent',
                ),
                headers: {
                  'Content-Type': 'application/json',
                  if (key.isNotEmpty) 'x-goog-api-key': key,
                },
                body: jsonEncode({
                  'system_instruction': {
                    'parts': [
                      {'text': systemPrompt},
                    ],
                  },
                  'contents': [
                    {
                      'role': 'user',
                      'parts': [
                        {'text': userPrompt},
                      ],
                    },
                  ],
                  'generationConfig': {'temperature': 0.4},
                }),
              )
              .timeout(_timeout);
        case AiProvider.openAiCompatible:
          response = await httpClient
              .post(
                Uri.parse('$baseUrl/chat/completions'),
                headers: {
                  'Content-Type': 'application/json',
                  if (key.isNotEmpty) 'Authorization': 'Bearer $key',
                },
                body: jsonEncode({
                  'model': settings.model,
                  'temperature': 0.4,
                  'messages': [
                    {'role': 'system', 'content': systemPrompt},
                    {'role': 'user', 'content': userPrompt},
                  ],
                }),
              )
              .timeout(_timeout);
      }

      // JSON est en UTF-8 par défaut, même sans en-tête charset.
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return AiReply.failure(
          AiErrorKind.provider,
          detail: _errorDetail(response, key, body),
        );
      }
      final text = switch (settings.provider) {
        AiProvider.gemini => _geminiText(body),
        AiProvider.openAiCompatible => _openAiText(body),
      };
      if (text.trim().isEmpty) {
        return AiReply.failure(AiErrorKind.provider);
      }
      return AiReply.success(text.trim());
    } on TimeoutException {
      return AiReply.failure(AiErrorKind.network);
    } catch (error) {
      // Jamais de contenu sensible dans les logs : seulement le type d'erreur.
      if (kDebugMode) debugPrint('AiService: requête échouée (${error.runtimeType})');
      return AiReply.failure(AiErrorKind.network);
    } finally {
      _inFlight = false;
    }
  }

  static String _openAiText(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return '';
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return '';
      final message = choices.first is Map ? (choices.first as Map)['message'] : null;
      if (message is! Map) return '';
      final content = message['content'];
      if (content is String) return content;
      // Certains serveurs renvoient une liste de morceaux.
      if (content is List) {
        return content
            .whereType<Map>()
            .map((part) => part['text']?.toString() ?? '')
            .join();
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  static String _geminiText(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return '';
      final candidates = decoded['candidates'];
      if (candidates is! List || candidates.isEmpty) return '';
      final content = candidates.first is Map ? (candidates.first as Map)['content'] : null;
      if (content is! Map) return '';
      final parts = content['parts'];
      if (parts is! List) return '';
      return parts
          .whereType<Map>()
          .map((part) =>
              part['thought'] == true ? '' : part['text']?.toString() ?? '')
          .join();
    } catch (_) {
      return '';
    }
  }

  /// Message d'erreur du fournisseur, tronqué et sans clé.
  static String _errorDetail(http.Response response, String key, String body) {
    String message = 'HTTP ${response.statusCode}';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map && error['message'] != null) {
          message = error['message'].toString();
        } else if (error is String) {
          message = error;
        } else if (decoded['message'] != null) {
          message = decoded['message'].toString();
        }
      }
    } catch (_) {}
    if (key.isNotEmpty) {
      message = message.replaceAll(key, '***');
    }
    return message.length > 200 ? message.substring(0, 200) : message;
  }
}
