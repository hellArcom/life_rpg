import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:life_rpg_dev/core/translations.dart';
import 'package:life_rpg_dev/providers/settings_provider.dart';
import 'package:life_rpg_dev/ui/screens/calendar_screen.dart';

/// Vérifie que le calendrier affiche les mois, les jours et le bouton de
/// format dans la langue choisie, pas seulement en anglais.
class _FixedSettingsNotifier extends SettingsNotifier {
  _FixedSettingsNotifier(String code)
      : _state = SettingsState(locale: Locale(code), languageChosen: true);

  final SettingsState _state;

  @override
  SettingsState build() => _state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    for (final code in supportedLanguageCodes) {
      await initializeDateFormatting(code);
    }
  });

  void useLargeView(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pumpCalendar(WidgetTester tester, String code) async {
    final container = ProviderContainer(overrides: [
      settingsProvider.overrideWith(() => _FixedSettingsNotifier(code)),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: CalendarScreen()),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(container.dispose);
  }

  testWidgets('en français : mois, jour et bouton de format sont traduits',
      (tester) async {
    useLargeView(tester);
    await pumpCalendar(tester, 'fr');
    final now = DateTime.now();

    expect(find.text(DateFormat.yMMMM('fr').format(now)), findsOneWidget);
    expect(find.text(DateFormat.yMMMM('en').format(now)), findsNothing);
    expect(find.text('lun.'), findsOneWidget);
    expect(find.text('2 semaines'), findsWidgets);
    expect(find.text('2 weeks'), findsNothing);

    // Le bouton passe par les trois formats, toujours en français.
    await tester.tap(find.text('2 semaines'));
    await tester.pumpAndSettle();
    expect(find.text('Semaine'), findsOneWidget);
    await tester.tap(find.text('Semaine'));
    await tester.pumpAndSettle();
    expect(find.text('Mois'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chaque langue proposée affiche son mois et ses libellés',
      (tester) async {
    useLargeView(tester);
    final now = DateTime.now();
    for (final code in supportedLanguageCodes) {
      await pumpCalendar(tester, code);
      final t = Translations(Translations.allLanguages[code]!);

      expect(
        find.text(DateFormat.yMMMM(code).format(now)),
        findsOneWidget,
        reason: 'mois en $code',
      );
      expect(
        find.text(t.calendarFormatTwoWeeks),
        findsWidgets,
        reason: 'bouton de format en $code',
      );
      expect(tester.takeException(), isNull, reason: 'exception en $code');
    }
  });
}
