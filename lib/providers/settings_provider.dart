import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/offline_manager.dart';

enum ColorBlindMode {
  none,
  protanopia,
  deuteranopia,
  tritanopia,
}

const List<String> supportedLanguageCodes = [
  'fr', 'en', 'es', 'zh', 'hi', 'ar', 'pt', 'ru', 'de', 'ja', 'vi', 'tr', 'id',
];

/// Noms natifs des langues proposées (utilisés dans les réglages et à
/// l'écran de premier lancement).
const Map<String, String> kLanguageNames = {
  'fr': 'Français',
  'en': 'English',
  'es': 'Español',
  'zh': '中文',
  'hi': 'हिंदी',
  'ar': 'العربية',
  'pt': 'Português',
  'ru': 'Русский',
  'de': 'Deutsch',
  'ja': '日本語',
  'vi': 'Tiếng Việt',
  'tr': 'Türkçe',
  'id': 'Indonesia',
};

/// Lit un enum par son nom sans jamais lever d'exception.
T _enumByName<T extends Enum>(List<T> values, dynamic name, T fallback) {
  if (name is String) {
    for (final value in values) {
      if (value.name == name) return value;
    }
  }
  return fallback;
}

/// Returns the system locale if supported (fr/en/es), otherwise English.
Locale _detectSystemLocale() {
  final system = ui.PlatformDispatcher.instance.locale;
  if (supportedLanguageCodes.contains(system.languageCode)) {
    return Locale(system.languageCode);
  }
  return const Locale('en');
}

class SettingsState {
  final ThemeMode themeMode;
  final Locale locale;
  final double textScale;
  final ColorBlindMode colorBlindMode;
  final bool highContrast;

  /// Écrans d'explication du premier lancement déjà vus.
  final bool introSeen;

  /// Rappels réglables : actif et heure de chacun.
  final bool questReminderEnabled;
  final int questReminderHour;
  final int questReminderMinute;
  final bool eveningReminderEnabled;
  final int eveningReminderHour;
  final int eveningReminderMinute;

  /// Vrai quand l'utilisateur a explicitement choisi sa langue.
  final bool languageChosen;

  /// Teinte appliquée au personnage (0 = couleurs d'origine).
  final double characterHue;

  /// Heure de fin de journée (0 = minuit, 1 à 23 = heure choisie, par
  /// exemple 4 h du matin ou 12 h pour midi).
  /// Les quêtes, le combo et la série changent de jour à cette heure.
  final int dayEndHour;

  /// Police OpenDyslexic pour faciliter la lecture en cas de dyslexie.
  final bool dyslexiaMode;

  SettingsState({
    this.themeMode = ThemeMode.dark,
    Locale? locale,
    this.textScale = 1.0,
    this.colorBlindMode = ColorBlindMode.none,
    this.highContrast = false,
    this.introSeen = false,
    this.questReminderEnabled = true,
    this.questReminderHour = 19,
    this.questReminderMinute = 0,
    this.eveningReminderEnabled = true,
    this.eveningReminderHour = 21,
    this.eveningReminderMinute = 0,
    this.languageChosen = false,
    this.characterHue = 0,
    this.dayEndHour = 0,
    this.dyslexiaMode = false,
  }) : locale = locale ?? _detectSystemLocale();

  SettingsState copyWith({
    ThemeMode? themeMode,
    Locale? locale,
    double? textScale,
    ColorBlindMode? colorBlindMode,
    bool? highContrast,
    bool? introSeen,
    bool? questReminderEnabled,
    int? questReminderHour,
    int? questReminderMinute,
    bool? eveningReminderEnabled,
    int? eveningReminderHour,
    int? eveningReminderMinute,
    bool? languageChosen,
    double? characterHue,
    int? dayEndHour,
    bool? dyslexiaMode,
  }) {
    return SettingsState(
      themeMode: themeMode ?? this.themeMode,
      locale: locale ?? this.locale,
      textScale: textScale ?? this.textScale,
      colorBlindMode: colorBlindMode ?? this.colorBlindMode,
      highContrast: highContrast ?? this.highContrast,
      introSeen: introSeen ?? this.introSeen,
      questReminderEnabled:
          questReminderEnabled ?? this.questReminderEnabled,
      questReminderHour: (questReminderHour ?? this.questReminderHour).clamp(0, 23),
      questReminderMinute:
          (questReminderMinute ?? this.questReminderMinute).clamp(0, 59),
      eveningReminderEnabled:
          eveningReminderEnabled ?? this.eveningReminderEnabled,
      eveningReminderHour:
          (eveningReminderHour ?? this.eveningReminderHour).clamp(0, 23),
      eveningReminderMinute:
          (eveningReminderMinute ?? this.eveningReminderMinute).clamp(0, 59),
      languageChosen: languageChosen ?? this.languageChosen,
      characterHue: (characterHue ?? this.characterHue).clamp(0, 360),
      dayEndHour: (dayEndHour ?? this.dayEndHour).clamp(0, 23),
      dyslexiaMode: dyslexiaMode ?? this.dyslexiaMode,
    );
  }

  String get colorBlindModeLabel {
    switch (colorBlindMode) {
      case ColorBlindMode.none:
        return 'Aucun';
      case ColorBlindMode.protanopia:
        return 'Protanopie (rouge)';
      case ColorBlindMode.deuteranopia:
        return 'Deutéranopie (vert)';
      case ColorBlindMode.tritanopia:
        return 'Tritanopie (bleu)';
    }
  }

  String localizedLabel(dynamic t) {
    // t is expected to be Translations, avoids import cycle by using dynamic
    try {
      switch (colorBlindMode) {
        case ColorBlindMode.none:
          return (t as dynamic).noColorBlind as String? ?? 'Aucun';
        case ColorBlindMode.protanopia:
          return (t as dynamic).protanopia as String? ?? 'Protanopie (rouge)';
        case ColorBlindMode.deuteranopia:
          return (t as dynamic).deuteranopia as String? ?? 'Deutéranopie (vert)';
        case ColorBlindMode.tritanopia:
          return (t as dynamic).tritanopia as String? ?? 'Tritanopie (bleu)';
      }
    } catch (_) {
      return colorBlindModeLabel;
    }
  }

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'languageCode': locale.languageCode,
    'textScale': textScale,
    'colorBlindMode': colorBlindMode.name,
    'highContrast': highContrast,
    'introSeen': introSeen,
    'questReminderEnabled': questReminderEnabled,
    'questReminderHour': questReminderHour,
    'questReminderMinute': questReminderMinute,
    'eveningReminderEnabled': eveningReminderEnabled,
    'eveningReminderHour': eveningReminderHour,
    'eveningReminderMinute': eveningReminderMinute,
    'languageChosen': languageChosen,
    'characterHue': characterHue,
    'dayEndHour': dayEndHour,
    'dyslexiaMode': dyslexiaMode,
  };

  factory SettingsState.fromJson(Map<String, dynamic> json) {
    final rawScale = json['textScale'];
    final textScale = rawScale is num ? rawScale.toDouble() : 1.0;
    final rawLanguage = json['languageCode'];
    final language = rawLanguage is String &&
            supportedLanguageCodes.contains(rawLanguage)
        ? rawLanguage
        : _detectSystemLocale().languageCode;
    final rawHue = json['characterHue'];
    final rawDayEnd = json['dayEndHour'];
    return SettingsState(
      themeMode: _enumByName(
        ThemeMode.values, json['themeMode'], ThemeMode.dark),
      locale: Locale(language),
      textScale: textScale.clamp(0.8, 1.5),
      colorBlindMode: _enumByName(
        ColorBlindMode.values, json['colorBlindMode'], ColorBlindMode.none),
      highContrast: json['highContrast'] == true,
      introSeen: json['introSeen'] == true,
      questReminderEnabled: json['questReminderEnabled'] != false,
      questReminderHour: (json['questReminderHour'] is num)
          ? (json['questReminderHour'] as num).toInt().clamp(0, 23)
          : 19,
      questReminderMinute: (json['questReminderMinute'] is num)
          ? (json['questReminderMinute'] as num).toInt().clamp(0, 59)
          : 0,
      eveningReminderEnabled: json['eveningReminderEnabled'] != false,
      eveningReminderHour: (json['eveningReminderHour'] is num)
          ? (json['eveningReminderHour'] as num).toInt().clamp(0, 23)
          : 21,
      eveningReminderMinute: (json['eveningReminderMinute'] is num)
          ? (json['eveningReminderMinute'] as num).toInt().clamp(0, 59)
          : 0,
      // Une sauvegarde qui contient déjà une langue vaut choix fait : les
      // utilisateurs existants ne revoient pas l'écran de premier lancement.
      languageChosen: json['languageChosen'] == true ||
          json.containsKey('languageCode'),
      characterHue: rawHue is num ? rawHue.toDouble().clamp(0, 360) : 0,
      dayEndHour: rawDayEnd is num ? rawDayEnd.toInt().clamp(0, 23) : 0,
      dyslexiaMode: json['dyslexiaMode'] == true,
    );
  }
}

class SettingsNotifier extends Notifier<SettingsState> {
  @override
  SettingsState build() {
    final savedData = OfflineManager.getData('settings');
    if (savedData != null && savedData is Map<String, dynamic>) {
      return SettingsState.fromJson(savedData);
    }
    return SettingsState();
  }

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    _save();
  }

  void setLocale(Locale locale) {
    state = state.copyWith(locale: locale, languageChosen: true);
    _save();
  }

  /// Choix explicite de la langue au premier lancement.
  void chooseLanguage(Locale locale) {
    state = state.copyWith(locale: locale, languageChosen: true);
    _save();
  }

  void setCharacterHue(double hue) {
    state = state.copyWith(characterHue: hue.clamp(0, 360));
    _save();
  }

  /// Heure de fin de journée (0 = minuit, 1 à 23 = heure personnalisée).
  void setDayEndHour(int hour) {
    state = state.copyWith(dayEndHour: hour.clamp(0, 23));
    _save();
  }

  /// Active ou désactive la police OpenDyslexic.
  void setDyslexiaMode(bool value) {
    state = state.copyWith(dyslexiaMode: value);
    _save();
  }

  void setTextScale(double scale) {
    state = state.copyWith(textScale: scale.clamp(0.8, 1.5));
    _save();
  }

  void setColorBlindMode(ColorBlindMode mode) {
    state = state.copyWith(colorBlindMode: mode);
    _save();
  }

  void setHighContrast(bool value) {
    state = state.copyWith(highContrast: value);
    _save();
  }

  /// Fin des écrans d'explication du premier lancement.
  void completeIntro() {
    state = state.copyWith(introSeen: true);
    _save();
  }

  void setQuestReminder({
    bool? enabled,
    int? hour,
    int? minute,
  }) {
    state = state.copyWith(
      questReminderEnabled: enabled,
      questReminderHour: hour,
      questReminderMinute: minute,
    );
    _save();
  }

  void setEveningReminder({
    bool? enabled,
    int? hour,
    int? minute,
  }) {
    state = state.copyWith(
      eveningReminderEnabled: enabled,
      eveningReminderHour: hour,
      eveningReminderMinute: minute,
    );
    _save();
  }

  Future<void> _save() async {
    try {
      await OfflineManager.saveData('settings', state.toJson());
    } catch (_) {}
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(SettingsNotifier.new);
