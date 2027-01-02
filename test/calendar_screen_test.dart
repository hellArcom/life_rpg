import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/providers/settings_provider.dart';
import 'package:life_rpg_dev/ui/screens/calendar_screen.dart';
import 'package:table_calendar/table_calendar.dart';

class _FixedSettingsNotifier extends SettingsNotifier {
  _FixedSettingsNotifier({String code = 'fr', double textScale = 1.5})
      : _state = SettingsState(
            locale: Locale(code),
            languageChosen: true,
            textScale: textScale);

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

  void useSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<ProviderContainer> pumpCalendar(
    WidgetTester tester, {
    String code = 'fr',
    double textScale = 1.5,
    bool withQuest = false,
  }) async {
    final container = ProviderContainer(overrides: [
      settingsProvider.overrideWith(
          () => _FixedSettingsNotifier(code: code, textScale: textScale)),
    ]);
    addTearDown(container.dispose);

    if (withQuest) {
      final now = DateTime.now();
      final category = container.read(gameProvider).categories.first;
      container.read(gameProvider.notifier).addQuest(Quest(
            id: 'calendar-test-quest',
            title: 'Quête du jour',
            description: '',
            difficulty: Difficulty.medium,
            category: category,
            startTime: DateTime(now.year, now.month, now.day, 9),
            dueDate: DateTime(now.year, now.month, now.day, 10),
          ));
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const CalendarScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('à 150 % : en-tête lisible, jours non coupés, formats utilisables',
      (tester) async {
    useSize(tester, const Size(360, 640));
    final now = DateTime.now();
    await pumpCalendar(tester);
    expect(tester.takeException(), isNull);

    // Le nom du mois et les jours de la semaine sont affichés en entier.
    expect(find.text(DateFormat.yMMMM('fr').format(now)), findsOneWidget);
    expect(find.text('lun.'), findsOneWidget);

    // Les hauteurs suivent la taille du texte au lieu de couper les jours.
    final calendar = tester.widget<TableCalendar<dynamic>>(
        find.byWidgetPredicate((widget) => widget is TableCalendar));
    expect(calendar.headerVisible, isFalse);
    final textScaler =
        MediaQuery.textScalerOf(tester.element(find.byType(CalendarScreen)));
    double measureHeight(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: ui.TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      return painter.height;
    }

    // Le texte réellement rendu tient dans la ligne des jours et dans une case.
    expect(
      calendar.daysOfWeekHeight,
      greaterThanOrEqualTo(
          measureHeight('lun.', calendar.daysOfWeekStyle.weekdayStyle)),
    );
    expect(
      calendar.rowHeight -
          calendar.calendarStyle.cellMargin.vertical,
      greaterThanOrEqualTo(measureHeight(
          '28', calendar.calendarStyle.selectedTextStyle)),
    );
    expect(calendar.calendarStyle.defaultTextStyle.fontSize, 14);

    // Les trois formats restent atteignables.
    await tester.tap(find.text('2 semaines'));
    await tester.pumpAndSettle();
    expect(find.text('Semaine'), findsOneWidget);
    await tester.tap(find.text('Semaine'));
    await tester.pumpAndSettle();
    expect(find.text('Mois'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('à 150 % : on change de mois avec les flèches', (tester) async {
    useSize(tester, const Size(360, 640));
    final now = DateTime.now();
    final nextMonth = DateTime(now.year, now.month + 1);
    await pumpCalendar(tester);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text(DateFormat.yMMMM('fr').format(nextMonth)), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(find.text(DateFormat.yMMMM('fr').format(now)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('en 2 semaines et en semaine, les flèches avancent d\'une page',
      (tester) async {
    useSize(tester, const Size(360, 640));
    await pumpCalendar(tester);

    double pageOf() {
      final pageView = tester.widget<PageView>(find.descendant(
        of: find.byWidgetPredicate((widget) => widget is TableCalendar),
        matching: find.byType(PageView),
      ));
      return pageView.controller!.page!;
    }

    // Passe en « 2 semaines » : la flèche droite avance de 2 semaines.
    await tester.tap(find.text('2 semaines'));
    await tester.pumpAndSettle();
    expect(find.text('Semaine'), findsOneWidget);
    var before = pageOf();
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(pageOf(), closeTo(before + 1, 0.01));

    // Passe en « Semaine » : la flèche gauche recule de 7 jours.
    await tester.tap(find.text('Semaine'));
    await tester.pumpAndSettle();
    expect(find.text('Mois'), findsOneWidget);
    before = pageOf();
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(pageOf(), closeTo(before - 1, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('à 150 % : chaque langue s\'affiche sans erreur', (tester) async {
    useSize(tester, const Size(360, 640));
    final now = DateTime.now();
    for (final code in supportedLanguageCodes) {
      await pumpCalendar(tester, code: code);
      expect(
        find.text(DateFormat.yMMMM(code).format(now)),
        findsOneWidget,
        reason: 'mois en $code',
      );
      expect(tester.takeException(), isNull, reason: 'exception en $code');
    }
  });

  testWidgets('à 150 % sur petit écran : les quêtes restent accessibles',
      (tester) async {
    useSize(tester, const Size(320, 568));
    await pumpCalendar(tester, withQuest: true);
    expect(tester.takeException(), isNull);

    // Le calendrier peut dépasser l'écran : la page défile jusqu'à la quête.
    await tester.drag(
        find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Quête du jour'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });
}
