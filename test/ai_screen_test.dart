import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/ai_provider.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/providers/settings_provider.dart';
import 'package:life_rpg_dev/services/ai_service.dart';
import 'package:life_rpg_dev/ui/screens/ai_screen.dart';

class _FixedSettingsNotifier extends SettingsNotifier {
  _FixedSettingsNotifier(SettingsState state) : _state = state;
  final SettingsState _state;
  @override
  SettingsState build() => _state;
}

class _FixedGameNotifier extends GameNotifier {
  _FixedGameNotifier(this.initial);
  final GameState initial;
  @override
  GameState build() => initial;
}

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _openAiAnswer(String content) => _json({
      'choices': [
        {
          'message': {'content': content}
        }
      ]
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secureStore = <String, String>{};
  Completer<void>? readGate;
  bool failWrite = false;
  final requests = <http.Request>[];

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = call.arguments is Map
            ? Map<String, dynamic>.from(call.arguments as Map)
            : const <String, dynamic>{};
        final key = args['key']?.toString();
        switch (call.method) {
          case 'read':
            if (readGate != null) await readGate!.future;
            return key == null ? null : secureStore[key];
          case 'write':
            if (failWrite) {
              throw PlatformException(code: 'storage', message: 'échec');
            }
            if (key != null) secureStore[key] = '${args['value']}';
            return null;
          case 'delete':
            if (key != null) secureStore.remove(key);
            return null;
          case 'containsKey':
            return key != null && secureStore.containsKey(key);
          case 'readAll':
            return Map<String, String>.from(secureStore);
          case 'deleteAll':
            secureStore.clear();
            return null;
        }
        return null;
      },
    );
  });

  setUp(() {
    secureStore.clear();
    readGate = null;
    failWrite = false;
    requests.clear();
    AiService.resetForTests();
    AiService.httpClient = MockClient((req) async {
      requests.add(req);
      return _openAiAnswer('[]');
    });
  });

  Future<ProviderContainer> pumpAi(
    WidgetTester tester, {
    GameState? gameState,
  }) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          () => _FixedSettingsNotifier(SettingsState(
            locale: const Locale('fr'),
            languageChosen: true,
          )),
        ),
        if (gameState != null)
          gameProvider.overrideWith(() => _FixedGameNotifier(gameState)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('fr'),
          supportedLocales: [Locale('fr')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: AiScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return container;
  }

  GameState gameStateWithQuests(List<Quest> quests) {
    final baseContainer = ProviderContainer();
    final base = baseContainer.read(gameProvider);
    baseContainer.dispose();
    return base.copyWith(
      quests: quests,
      user: base.user.copyWith(soundVolume: 0, hapticLevel: 0),
    );
  }

  Finder fieldByLabel(String label) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label);

  Future<void> pumpAsync(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('la clé saisie sans Enregistrer sert tout de suite à Suggérer',
      (tester) async {
    AiService.httpClient = MockClient((req) async {
      requests.add(req);
      return _openAiAnswer(jsonEncode([
        {
          'title': 'Boire deux litres d\'eau',
          'description': 'Tout au long de la journée',
          'difficulty': 'easy',
          'category': '',
        }
      ]));
    });
    await pumpAi(tester);
    await tester.enterText(fieldByLabel('Clé API'), ' sk-test ');
    final suggest = find.widgetWithText(FilledButton, 'Suggérer des quêtes');
    await tester.ensureVisible(suggest);
    await tester.tap(suggest);
    await pumpAsync(tester);

    expect(requests, hasLength(1));
    expect(requests.single.headers['Authorization'], 'Bearer sk-test');
    expect(secureStore['ai_api_key'], 'sk-test');
    expect(find.text('Boire deux litres d\'eau'), findsOneWidget);
  });

  testWidgets('changer de fournisseur efface l\'ancienne clé',
      (tester) async {
    secureStore['ai_api_key'] = 'sk-ancienne';
    await pumpAi(tester);
    await tester.tap(find.text('OpenAI compatible'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Gemini').last);
    await pumpAsync(tester);

    expect(secureStore['ai_api_key'], isNull);
    expect(
      tester.widget<TextField>(fieldByLabel('Adresse (API)')).controller!.text,
      'https://generativelanguage.googleapis.com/v1beta',
    );
  });

  testWidgets('une adresse invalide est refusée sans appel réseau',
      (tester) async {
    await pumpAi(tester);
    await tester.enterText(fieldByLabel('Adresse (API)'), 'pas une url');
    await tester.ensureVisible(find.text('Enregistrer'));
    await tester.tap(find.text('Enregistrer'));
    await pumpAsync(tester);

    expect(find.textContaining('Adresse invalide'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets('un échec du stockage sécurisé est annoncé', (tester) async {
    failWrite = true;
    await pumpAi(tester);
    await tester.enterText(fieldByLabel('Clé API'), 'sk-test');
    await tester.ensureVisible(find.text('Enregistrer'));
    await tester.tap(find.text('Enregistrer'));
    await pumpAsync(tester);

    expect(find.textContaining('Impossible d\'enregistrer la clé'),
        findsOneWidget);
    expect(secureStore['ai_api_key'], isNull);
  });

  testWidgets('une liste vide affiche aucune suggestion sans erreur',
      (tester) async {
    secureStore['ai_api_key'] = 'sk-test';
    AiService.httpClient = MockClient((req) async {
      requests.add(req);
      return _openAiAnswer('[]');
    });
    await pumpAi(tester);
    final suggest = find.widgetWithText(FilledButton, 'Suggérer des quêtes');
    await tester.ensureVisible(suggest);
    await tester.tap(suggest);
    await pumpAsync(tester);

    expect(requests, hasLength(1));
    expect(find.text('Aucune suggestion reçue'), findsOneWidget);
    expect(find.text('Réponse du fournisseur IA illisible'), findsNothing);
  });

  testWidgets('valider puis marquer terminée termine la quête et réinitialise',
      (tester) async {
    secureStore['ai_api_key'] = 'sk-test';
    AiService.httpClient = MockClient((req) async {
      requests.add(req);
      return _openAiAnswer('VALIDE\nTu as bien couru 5 km.');
    });
    final created = DateTime.now().subtract(const Duration(minutes: 10));
    final baseContainer = ProviderContainer();
    final base = baseContainer.read(gameProvider);
    baseContainer.dispose();
    final category = base.categories.first;
    final container = await pumpAi(
      tester,
      gameState: gameStateWithQuests([
        Quest(
          id: 'q1',
          title: 'Courir 5 km',
          description: '',
          difficulty: Difficulty.medium,
          category: category,
          createdAt: created,
        ),
        Quest(
          id: 'q2',
          title: 'Lire 10 pages',
          description: '',
          difficulty: Difficulty.easy,
          category: category,
          createdAt: created,
        ),
      ]),
    );
    final dropdown = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Courir 5 km').last);
    await tester.pump();
    await tester.enterText(
        fieldByLabel('Décrivez ce que vous avez fait'), 'J\'ai couru 5,2 km');
    await tester.pump();
    final validate = find.widgetWithText(FilledButton, 'Valider une quête');
    await tester.ensureVisible(validate);
    expect(tester.widget<FilledButton>(validate).onPressed, isNotNull);
    await tester.tap(validate);
    await pumpAsync(tester);

    expect(requests, hasLength(1));
    expect(find.text('L\'IA valide cette quête'), findsOneWidget);
    expect(find.text('Tu as bien couru 5 km.'), findsOneWidget);
    await tester.ensureVisible(find.text('Marquer terminée'));
    await tester.tap(find.text('Marquer terminée'));
    await pumpAsync(tester);

    expect(
      container.read(gameProvider).quests.firstWhere((q) => q.id == 'q1').status,
      QuestStatus.completed,
    );
    expect(find.text('L\'IA valide cette quête'), findsNothing);
    final dropdownAfter = tester.widget<DropdownButtonFormField<String>>(
        find.byType(DropdownButtonFormField<String>));
    expect(dropdownAfter.initialValue, isNull);
    // Laisse le minuteur de sauvegarde différée se terminer.
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('modifier le texte efface le verdict affiché', (tester) async {
    secureStore['ai_api_key'] = 'sk-test';
    AiService.httpClient = MockClient((req) async {
      requests.add(req);
      return _openAiAnswer('VALIDE\nBien joué.');
    });
    final created = DateTime.now().subtract(const Duration(minutes: 10));
    final baseContainer = ProviderContainer();
    final base = baseContainer.read(gameProvider);
    baseContainer.dispose();
    await pumpAi(
      tester,
      gameState: gameStateWithQuests([
        Quest(
          id: 'q1',
          title: 'Courir 5 km',
          description: '',
          difficulty: Difficulty.medium,
          category: base.categories.first,
          createdAt: created,
        ),
      ]),
    );
    final dropdown = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Courir 5 km').last);
    await tester.pump();
    final field = fieldByLabel('Décrivez ce que vous avez fait');
    await tester.enterText(field, 'J\'ai couru 5,2 km');
    await tester.pump();
    final validate = find.widgetWithText(FilledButton, 'Valider une quête');
    await tester.ensureVisible(validate);
    await tester.tap(validate);
    await pumpAsync(tester);
    expect(find.text('L\'IA valide cette quête'), findsOneWidget);

    await tester.enterText(field, 'J\'ai couru 6 km');
    await tester.pump();
    expect(find.text('L\'IA valide cette quête'), findsNothing);
  });

  testWidgets('une réponse de suggestion illisible affiche une erreur',
      (tester) async {
    secureStore['ai_api_key'] = 'sk-test';
    AiService.httpClient = MockClient((req) async {
      requests.add(req);
      return _openAiAnswer('pas de JSON ici');
    });
    await pumpAi(tester);
    final suggest = find.widgetWithText(FilledButton, 'Suggérer des quêtes');
    await tester.ensureVisible(suggest);
    await tester.tap(suggest);
    await pumpAsync(tester);

    expect(requests, hasLength(1));
    expect(find.text('Réponse du fournisseur IA illisible'), findsOneWidget);
  });

  test('deux demandes simultanées n\'envoient qu\'une requête', () async {
    secureStore['ai_api_key'] = 'sk-test';
    readGate = Completer<void>();
    final httpGate = Completer<http.Response>();
    AiService.httpClient = MockClient((req) async {
      requests.add(req);
      return httpGate.future;
    });
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          () => _FixedSettingsNotifier(SettingsState(
            locale: const Locale('fr'),
            languageChosen: true,
          )),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(aiProvider);
    await Future<void>.delayed(Duration.zero);
    final notifier = container.read(aiProvider.notifier);
    final first =
        notifier.suggestQuests(categories: const [], level: 1, count: 2);
    final second =
        notifier.suggestQuests(categories: const [], level: 1, count: 2);
    await Future<void>.delayed(Duration.zero);
    readGate!.complete();
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(requests, hasLength(1));
    expect(container.read(aiProvider).busy, isTrue);
    expect(container.read(aiProvider).errorKind, AiErrorKind.none);
    httpGate.complete(_openAiAnswer(jsonEncode([
      {'title': 'Marcher', 'difficulty': 'easy'},
      {'title': 'Lire', 'difficulty': 'medium'},
    ])));
    await Future.wait([first, second]);
    final state = container.read(aiProvider);
    expect(state.busy, isFalse);
    expect(state.errorKind, AiErrorKind.none);
    expect(state.suggestions, hasLength(2));
    expect(requests, hasLength(1));
  });
}
