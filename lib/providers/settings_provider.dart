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

  SettingsState({
    this.themeMode = ThemeMode.dark,
    Locale? locale,
    this.textScale = 1.0,
    this.colorBlindMode = ColorBlindMode.none,
    this.highContrast = false,
  }) : locale = locale ?? _detectSystemLocale();

  SettingsState copyWith({
    ThemeMode? themeMode,
    Locale? locale,
    double? textScale,
    ColorBlindMode? colorBlindMode,
    bool? highContrast,
  }) {
    return SettingsState(
      themeMode: themeMode ?? this.themeMode,
      locale: locale ?? this.locale,
      textScale: textScale ?? this.textScale,
      colorBlindMode: colorBlindMode ?? this.colorBlindMode,
      highContrast: highContrast ?? this.highContrast,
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
  };

  factory SettingsState.fromJson(Map<String, dynamic> json) {
    final rawScale = json['textScale'];
    final textScale = rawScale is num ? rawScale.toDouble() : 1.0;
    final rawLanguage = json['languageCode'];
    final language = rawLanguage is String &&
            supportedLanguageCodes.contains(rawLanguage)
        ? rawLanguage
        : _detectSystemLocale().languageCode;
    return SettingsState(
      themeMode: _enumByName(
        ThemeMode.values, json['themeMode'], ThemeMode.dark),
      locale: Locale(language),
      textScale: textScale.clamp(0.8, 1.5),
      colorBlindMode: _enumByName(
        ColorBlindMode.values, json['colorBlindMode'], ColorBlindMode.none),
      highContrast: json['highContrast'] == true,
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
    state = state.copyWith(locale: locale);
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

  Future<void> _save() async {
    try {
      await OfflineManager.saveData('settings', state.toJson());
    } catch (_) {}
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(SettingsNotifier.new);
