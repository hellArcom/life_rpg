import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'core/app_theme.dart';
import 'core/color_blind_filter.dart';
import 'core/offline_manager.dart';
import 'services/notification_service.dart';
import 'ui/screens/main_navigation_screen.dart';
import 'ui/screens/language_onboarding_screen.dart';
import 'ui/screens/intro_screen.dart';
import 'providers/settings_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Toutes les langues proposées dans les réglages doivent être initialisées,
  // sinon un changement de locale casse les formats de date.
  for (final code in supportedLanguageCodes) {
    try {
      await initializeDateFormatting(code);
    } catch (_) {}
  }
  final systemLang = ui.PlatformDispatcher.instance.locale.languageCode;
  if (!supportedLanguageCodes.contains(systemLang)) {
    try {
      await initializeDateFormatting(systemLang);
    } catch (_) {}
  }

  await NotificationService.init();
  await OfflineManager.init();
  
  runApp(
    const ProviderScope(
      child: LifeRPGApp(),
    ),
  );
}

class LifeRPGApp extends ConsumerWidget {
  const LifeRPGApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    final String fontFamily =
        settings.dyslexiaMode ? 'OpenDyslexic' : 'Montserrat';
    final ThemeData lightTheme = settings.highContrast
        ? AppTheme.lightThemeHighContrast(fontFamily: fontFamily)
        : AppTheme.lightTheme(fontFamily: fontFamily);
    final ThemeData darkTheme = settings.highContrast
        ? AppTheme.darkThemeHighContrast(fontFamily: fontFamily)
        : AppTheme.darkTheme(fontFamily: fontFamily);

    return MaterialApp(
      title: 'Life RPG',
      scaffoldMessengerKey: NotificationService.messengerKey,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: settings.themeMode,
      locale: settings.locale,
      // Une seule liste de langues : celle des réglages.
      supportedLocales:
          supportedLanguageCodes.map((code) => Locale(code)).toList(),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final content = MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(settings.textScale),
          ),
          child: child!,
        );
        return ColorBlindFilter.wrap(settings.colorBlindMode, content);
      },
      // Langue, puis trois écrans d'explication, puis l'app.
      home: !settings.languageChosen
          ? const LanguageOnboardingScreen()
          : settings.introSeen
              ? const MainNavigationScreen()
              : const IntroScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}
