import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../providers/settings_provider.dart';
import '../../providers/game_provider.dart';
import '../../core/translations.dart';
import '../../services/notification_service.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final gameNotifier = ref.read(gameProvider.notifier);
    final user = ref.watch(gameProvider).user;

    return Scaffold(
      appBar: AppBar(
        title: Text(t.settings),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          _buildSectionHeader(t.appearance),
          ListTile(
            title: Text(t.theme),
            subtitle: Text(_themeModeToString(settings.themeMode, t)),
            leading: const Icon(Icons.palette),
            onTap: () => _showThemeDialog(context, settingsNotifier, settings.themeMode, t),
          ),
          const Divider(),
          ListTile(
            title: Text(t.language),
            subtitle: Text(_localeToString(settings.locale)),
            leading: const Icon(Icons.language),
            onTap: () => _showLanguageDialog(context, settingsNotifier, settings.locale, t),
          ),
          const Divider(),
          // Accessibility: Text scaling
          ListTile(
            title: Text(t.textScale),
            subtitle: Slider(
              value: settings.textScale,
              min: 0.8,
              max: 1.5,
              divisions: 7,
              label: '${(settings.textScale * 100).round()}%',
              onChanged: (v) => settingsNotifier.setTextScale(v),
            ),
            leading: const Icon(Icons.text_fields),
          ),
          const Divider(),
          // Accessibility: OpenDyslexic font
          ListTile(
            title: Text(t.dyslexiaMode),
            subtitle: Text(settings.dyslexiaMode ? t.enabled : t.disabled),
            leading: const Icon(Icons.spellcheck),
            trailing: Switch(
              value: settings.dyslexiaMode,
              onChanged: (v) => settingsNotifier.setDyslexiaMode(v),
            ),
          ),
          const Divider(),
          // Accessibility: High contrast
          ListTile(
            title: Text(t.highContrast),
            subtitle: Text(settings.highContrast ? t.enabled : t.disabled),
            leading: const Icon(Icons.contrast),
            trailing: Switch(
              value: settings.highContrast,
              onChanged: (v) => settingsNotifier.setHighContrast(v),
            ),
          ),
          const Divider(),
          // Accessibility: Color blind mode
          ListTile(
            title: Text(t.colorBlindMode),
            subtitle: Text(settings.colorBlindModeLabel),
            leading: const Icon(Icons.color_lens),
            onTap: () => _showColorBlindModeDialog(context, settingsNotifier, settings.colorBlindMode, t),
          ),
          const Divider(),
          _buildSectionHeader(t.audio),
          ListTile(
            title: Text(t.soundVolume),
            subtitle: Slider(
              value: user.soundVolume,
              min: 0,
              max: 1,
              divisions: 10,
              label: '${(user.soundVolume * 100).round()}%',
              onChanged: (v) => gameNotifier.setSoundVolume(v),
            ),
            leading: Icon(
              user.soundVolume == 0 ? Icons.volume_off : Icons.volume_up,
            ),
          ),
          ListTile(
            title: Text(t.hapticLevel),
            subtitle: ToggleButtons(
              isSelected: [
                user.hapticLevel == 0,
                user.hapticLevel == 1,
                user.hapticLevel == 2,
                user.hapticLevel == 3,
              ],
              onPressed: (i) => gameNotifier.setHapticLevel(i),
              borderRadius: BorderRadius.circular(8),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 36),
              children: [
                const Icon(Icons.vibration, size: 18),
                Text(t.hapticLow, style: const TextStyle(fontSize: 12)),
                Text(t.hapticMedium, style: const TextStyle(fontSize: 12)),
                Text(t.hapticHigh, style: const TextStyle(fontSize: 12)),
              ],
            ),
            leading: const Icon(Icons.vibration),
          ),
          const Divider(),
          _buildSectionHeader(t.reminders),
          ListTile(
            title: Text(t.questReminderLabel),
            subtitle: Text(_timeLabel(
                settings.questReminderHour, settings.questReminderMinute)),
            leading: const Icon(Icons.alarm),
            trailing: Switch(
              value: settings.questReminderEnabled,
              onChanged: (v) {
                settingsNotifier.setQuestReminder(enabled: v);
                _applyReminders(ref, t);
              },
            ),
            onTap: settings.questReminderEnabled
                ? () => _pickReminderTime(
                      context,
                      ref,
                      t,
                      hour: settings.questReminderHour,
                      minute: settings.questReminderMinute,
                      evening: false,
                    )
                : null,
          ),
          ListTile(
            title: Text(t.eveningReminderLabel),
            subtitle: Text(_timeLabel(
                settings.eveningReminderHour, settings.eveningReminderMinute)),
            leading: const Icon(Icons.nightlight_round),
            trailing: Switch(
              value: settings.eveningReminderEnabled,
              onChanged: (v) {
                settingsNotifier.setEveningReminder(enabled: v);
                _applyReminders(ref, t);
              },
            ),
            onTap: settings.eveningReminderEnabled
                ? () => _pickReminderTime(
                      context,
                      ref,
                      t,
                      hour: settings.eveningReminderHour,
                      minute: settings.eveningReminderMinute,
                      evening: true,
                    )
                : null,
          ),
          const Divider(),
          _buildSectionHeader(t.dayEndSection),
          ListTile(
            title: Text(t.dayEndLabel),
            subtitle: Text(_dayEndLabel(settings.dayEndHour, t)),
            leading: const Icon(Icons.schedule),
            onTap: () => _showDayEndDialog(context, ref, settings.dayEndHour, t),
          ),
          const Divider(),
          _buildSectionHeader(t.myData),
          ListTile(
            title: Text(t.resetData),
            leading: const Icon(Icons.restart_alt),
            onTap: () => _confirmReset(context, ref, t),
          ),
          FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              return ListTile(
                title: Text(t.appVersion),
                subtitle: Text(info == null
                    ? t.loading
                    : '${info.version} (${info.buildNumber})'),
                leading: const Icon(Icons.info_outline),
              );
            },
          ),
        ],
      ),
    );
  }

  String _timeLabel(int hour, int minute) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  String _dayEndLabel(int hour, Translations t) =>
      hour == 0 ? t.dayEndMidnight : t.dayEndAt(hour);

  /// Choix de l'heure de fin de journée : minuit à 6 h ou heure libre.
  void _showDayEndDialog(
      BuildContext context, WidgetRef ref, int current, Translations t) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(t.dayEndLabel),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.dayEndDesc,
                  style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(dialogContext)
                          .colorScheme
                          .onSurfaceVariant)),
              const SizedBox(height: 8),
              for (var hour = 0; hour <= 6; hour++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_dayEndLabel(hour, t)),
                  trailing: Icon(hour == current
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
                  onTap: () {
                    ref.read(settingsProvider.notifier).setDayEndHour(hour);
                    // Recalcule tout de suite la journée en cours.
                    ref.read(gameProvider.notifier).checkDailyPenalties();
                    Navigator.pop(dialogContext);
                  },
                ),
              const Divider(),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.access_time),
                title: Text(t.dayEndCustom),
                subtitle: current > 6 ? Text(_dayEndLabel(current, t)) : null,
                trailing: Icon(current > 6
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _showDayEndHourPicker(context, ref, current, t);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Sélecteur libre de l'heure de fin de journée (0 à 23 h).
  void _showDayEndHourPicker(
      BuildContext context, WidgetRef ref, int current, Translations t) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(t.dayEndLabel),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.dayEndDesc,
                  style: TextStyle(
                    fontSize: 13,
                    color:
                        Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var hour = 0; hour < 24; hour++)
                      ChoiceChip(
                        label: Text(_dayEndLabel(hour, t)),
                        selected: hour == current,
                        onSelected: (_) {
                          ref
                              .read(settingsProvider.notifier)
                              .setDayEndHour(hour);
                          ref
                              .read(gameProvider.notifier)
                              .checkDailyPenalties();
                          Navigator.pop(dialogContext);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Replanifie les deux rappels (heure et activation).
  void _applyReminders(WidgetRef ref, Translations t) {
    final s = ref.read(settingsProvider);
    NotificationService.scheduleDailyProactiveReminder(
      t,
      enabled: s.questReminderEnabled,
      hour: s.questReminderHour,
      minute: s.questReminderMinute,
    );
    NotificationService.scheduleEveningEntryReminder(
      t,
      enabled: s.eveningReminderEnabled,
      hour: s.eveningReminderHour,
      minute: s.eveningReminderMinute,
    );
  }

  Future<void> _pickReminderTime(
    BuildContext context,
    WidgetRef ref,
    Translations t, {
    required int hour,
    required int minute,
    required bool evening,
  }) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
    );
    if (picked == null) return;
    final notifier = ref.read(settingsProvider.notifier);
    if (evening) {
      notifier.setEveningReminder(hour: picked.hour, minute: picked.minute);
    } else {
      notifier.setQuestReminder(hour: picked.hour, minute: picked.minute);
    }
    _applyReminders(ref, t);
  }

  Future<void> _confirmReset(
      BuildContext context, WidgetRef ref, Translations t) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(t.resetData),
        content: Text(t.resetDataConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(t.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(t.resetData, style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    ref.read(gameProvider.notifier).resetLocalData();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.resetDataDone)),
    );
  }

  Widget _buildSectionHeader(String title) {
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

  String _themeModeToString(ThemeMode mode, Translations t) {
    switch (mode) {
      case ThemeMode.system:
        return t.system;
      case ThemeMode.light:
        return t.light;
      case ThemeMode.dark:
        return t.dark;
    }
  }

  String _localeToString(Locale locale) =>
      kLanguageNames[locale.languageCode] ?? locale.languageCode;

  void _showThemeDialog(BuildContext context, SettingsNotifier notifier, ThemeMode currentMode, Translations t) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(t.chooseTheme),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: ThemeMode.values.map((mode) {
            return ListTile(
              title: Text(_themeModeToString(mode, t)),
              trailing: Icon(mode == currentMode
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              onTap: () {
                notifier.setThemeMode(mode);
                Navigator.pop(context);
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showLanguageDialog(BuildContext context, SettingsNotifier notifier, Locale currentLocale, Translations t) {
    // Une seule liste de langues : celle de `settings_provider`.
    final languages =
        supportedLanguageCodes.map((code) => Locale(code)).toList();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(t.chooseLanguage),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: languages.map((locale) {
                return ListTile(
                  title: Text(_localeToString(locale)),
                  trailing: Icon(locale == currentLocale
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
                  onTap: () {
                    notifier.setLocale(locale);
                    Navigator.pop(context);
                  },
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }

  void _showColorBlindModeDialog(BuildContext context, SettingsNotifier notifier, ColorBlindMode currentMode, Translations t) {
    final modes = [
      ColorBlindMode.none,
      ColorBlindMode.protanopia,
      ColorBlindMode.deuteranopia,
      ColorBlindMode.tritanopia,
    ];

    String modeToString(ColorBlindMode mode, Translations t) {
      switch (mode) {
        case ColorBlindMode.none:
          return t.noColorBlind;
        case ColorBlindMode.protanopia:
          return t.protanopia;
        case ColorBlindMode.deuteranopia:
          return t.deuteranopia;
        case ColorBlindMode.tritanopia:
          return t.tritanopia;
      }
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(t.chooseColorBlindMode),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: modes.map((mode) {
            return ListTile(
              title: Text(modeToString(mode, t)),
              trailing: Icon(mode == currentMode
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              onTap: () {
                notifier.setColorBlindMode(mode);
                Navigator.pop(context);
              },
            );
          }).toList(),
        ),
      ),
    );
  }
}