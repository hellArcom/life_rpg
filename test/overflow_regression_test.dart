import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:life_rpg_dev/core/ai_quests.dart';
import 'package:life_rpg_dev/core/app_theme.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/ai_provider.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/providers/settings_provider.dart';
import 'package:life_rpg_dev/services/ai_service.dart';
import 'package:life_rpg_dev/ui/screens/account_link_screen.dart';
import 'package:life_rpg_dev/ui/screens/ai_screen.dart';
import 'package:life_rpg_dev/ui/screens/bets_screen.dart';
import 'package:life_rpg_dev/ui/screens/calendar_screen.dart';
import 'package:life_rpg_dev/ui/screens/character_customization_screen.dart';
import 'package:life_rpg_dev/ui/screens/create_guild_screen.dart';
import 'package:life_rpg_dev/ui/screens/evening_entry_screen.dart';
import 'package:life_rpg_dev/ui/screens/evening_history_screen.dart';
import 'package:life_rpg_dev/ui/screens/gdpr_screen.dart';
import 'package:life_rpg_dev/ui/screens/guild_leaderboard_screen.dart';
import 'package:life_rpg_dev/ui/screens/guilds_screen.dart';
import 'package:life_rpg_dev/ui/screens/home_screen.dart';
import 'package:life_rpg_dev/ui/screens/intro_screen.dart';
import 'package:life_rpg_dev/ui/screens/language_onboarding_screen.dart';
import 'package:life_rpg_dev/ui/screens/leaderboard_screen.dart';
import 'package:life_rpg_dev/ui/screens/main_navigation_screen.dart';
import 'package:life_rpg_dev/ui/screens/others_screen.dart';
import 'package:life_rpg_dev/ui/screens/quests_screen.dart';
import 'package:life_rpg_dev/ui/screens/referral_screen.dart';
import 'package:life_rpg_dev/ui/screens/settings_screen.dart';
import 'package:life_rpg_dev/ui/screens/share_progress_screen.dart';
import 'package:life_rpg_dev/ui/screens/shop_screen.dart';
import 'package:life_rpg_dev/ui/screens/skills_screen.dart';
import 'package:life_rpg_dev/ui/screens/streak_milestones_screen.dart';
import 'package:life_rpg_dev/ui/screens/update_screen.dart';
import 'package:life_rpg_dev/ui/screens/weekly_summary_screen.dart';
import 'package:life_rpg_dev/ui/widgets/add_quest_dialog.dart';
import 'package:life_rpg_dev/ui/widgets/celebration_overlay.dart';
import 'package:life_rpg_dev/ui/widgets/quick_add_quest_sheet.dart';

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

class _FixedAiNotifier extends AiNotifier {
  _FixedAiNotifier(this.initial);
  final AiState initial;
  @override
  AiState build() => initial;
}

GameState seededState({
  int weeklyChestProgress = 2,
  bool weeklyChestClaimed = false,
}) {
  final container = ProviderContainer();
  final base = container.read(gameProvider);
  container.dispose();
  final now = DateTime.now();
  final cats = base.categories;
  final quests = [
    Quest(
      id: 'q1',
      title: 'Préparer le rapport mensuel très important',
      description: 'Une description assez longue pour tester les retours.',
      difficulty: Difficulty.medium,
      category: cats[0],
      startTime: now,
      dueDate: now.add(const Duration(hours: 2)),
      frequency: QuestFrequency.daily,
    ),
    Quest(
      id: 'q2',
      title: 'Faire du sport',
      description: '',
      difficulty: Difficulty.easy,
      category: cats[1],
      status: QuestStatus.completed,
      lastCompletedDate: now,
    ),
    Quest(
      id: 'q3',
      title: 'Objectif long',
      description: '',
      difficulty: Difficulty.hard,
      category: cats[2],
    ),
    Quest(
      id: 'q4',
      title: 'Étape 1',
      description: '',
      difficulty: Difficulty.easy,
      category: cats[2],
      parentId: 'q3',
    ),
  ];
  final members = [
    GuildMember(
      uid: 'u1',
      pseudo: 'ChevalierAlexandre',
      level: 5,
      xp: 350,
      role: GuildRole.chief,
      joinedAt: now.subtract(const Duration(days: 20)),
    ),
    GuildMember(
      uid: 'u2',
      pseudo: 'MarieLaSage',
      level: 8,
      xp: 1200,
      role: GuildRole.member,
      joinedAt: now.subtract(const Duration(days: 10)),
    ),
  ];
  final guild = Guild(
    id: 'g1',
    name: 'Les Chevaliers du Code',
    description: 'Une guilde de développeurs passionnés et de héros du quotidien.',
    joinType: GuildJoinType.open,
    members: members,
    totalXp: 50000,
    level: 4,
    avgLevel: 5.5,
    myRole: 'chief',
  );
  final otherGuild = Guild(
    id: 'g2',
    name: 'Les Gardiens de la Constance',
    description: 'Une guilde tranquille pour progresser chaque jour.',
    joinType: GuildJoinType.criteria,
    minLevel: 3,
    memberCount: 12,
    totalXp: 25000,
    level: 3,
    avgLevel: 6.2,
  );
  return base.copyWith(
    user: base.user.copyWith(
      pseudo: 'ChevalierAlexandre',
      coins: 1250,
      globalXp: 350,
      level: 5,
      streak: 12,
      comboDays: 4,
      streakFreezeDaysLeft: 2,
      badgeIds: base.availableBadges.map((b) => b.id).toList(),
    ),
    quests: quests,
    skills: base.skills
        .map((s) => s.copyWith(xp: 120, level: 2, xpHistory: [10, 20, 0, 35, 5, 30, 20]))
        .toList(),
    leaderboard: [
      LeaderboardEntry(
          pseudo: 'ChevalierAlexandreLeGrand',
          level: 12,
          totalXp: 12500,
          streak: 45,
          rank: 1),
      LeaderboardEntry(
          pseudo: 'Marie', level: 7, totalXp: 3400, streak: 8, rank: 2),
    ],
    currentGuild: guild,
    myGuilds: [guild],
    availableGuilds: [otherGuild],
    guildMembers: members,
    guildQuests: [
      GuildQuest(
        id: 'gq1',
        guildId: 'g1',
        title: 'Terminer 20 quêtes ensemble cette semaine',
        description: 'Chaque membre compte ses quêtes terminées.',
        xpReward: 500,
        coinReward: 100,
        creatorUid: 'u1',
        creatorPseudo: 'ChevalierAlexandre',
        createdAt: now,
      ),
    ],
    guildMessages: [
      ChatMessage(
        id: 'm1',
        senderName: 'ChevalierAlexandre',
        senderId: 'u1',
        text: 'Salut à tous, prêts pour la quête de guilde de cette semaine ?',
        timestamp: now,
        room: 'g1',
      ),
    ],
    weeklyXpLog: [10, 30, 0, 50, 20, 0, 70],
    weeklyChestProgress: weeklyChestProgress,
    // Lundi de la semaine en cours : sinon le coffre est remis à zéro.
    weeklyChestWeekStart:
        DateTime(now.year, now.month, now.day - (now.weekday - 1)),
    weeklyChestClaimed: weeklyChestClaimed,
    bets: [
      Bet(
        id: 'b1',
        title: 'Courir 10 kilomètres avant la fin du mois',
        linkedQuestIds: ['q1'],
        deadline: now.add(const Duration(days: 3)),
      ),
    ],
    eveningLog: [
      EveningEntry(
        date: now.subtract(const Duration(days: 1)),
        text: 'Une journée bien remplie avec beaucoup de choses faites.',
        mood: 'happy',
        coinReward: 10,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('OpenDyslexic');
    for (final f in ['Regular', 'Bold', 'Italic', 'BoldItalic']) {
      loader.addFont(rootBundle.load('assets/fonts/OpenDyslexic-$f.otf'));
    }
    await loader.load();
    await initializeDateFormatting();
  });

  Future<List<String>> pumpProbe(
    WidgetTester tester,
    Widget screen, {
    double textScale = 1.0,
    String code = 'fr',
    Size size = const Size(360, 640),
    bool weeklyChestClaimed = false,
    int weeklyChestProgress = 2,
    AiState? aiState,
    Future<void> Function()? afterPump,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = seededState(
      weeklyChestClaimed: weeklyChestClaimed,
      weeklyChestProgress: weeklyChestProgress,
    );
    final container = ProviderContainer(overrides: [
      gameProvider.overrideWith(() => _FixedGameNotifier(state)),
      settingsProvider.overrideWith(
        () => _FixedSettingsNotifier(SettingsState(
          locale: Locale(code),
          languageChosen: true,
          textScale: textScale,
        )),
      ),
      if (aiState != null)
        aiProvider.overrideWith(() => _FixedAiNotifier(aiState)),
    ]);
    addTearDown(container.dispose);

    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (details) {
      final s = details.exceptionAsString();
      // Erreur Hive attendue dans les tests sans openBox() : sans rapport.
      if (s.contains('HiveError: Box not found')) return;
      errors.add(s);
      FlutterError.dumpErrorToConsole(details, forceReport: true);
    };
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme(fontFamily: 'OpenDyslexic'),
            locale: Locale(code),
            supportedLocales: const [Locale('fr'), Locale('en'), Locale('de')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: screen,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (afterPump != null) await afterPump();
      // Fait défiler chaque liste verticale jusqu'au bout pour construire
      // les éléments paresseux (ListView.builder, grilles, etc.).
      for (var pass = 0; pass < 8; pass++) {
        var moved = false;
        final scrollables = find.byWidgetPredicate((w) =>
            w is Scrollable && w.axisDirection == AxisDirection.down);
        for (final element in scrollables.evaluate()) {
          final state =
              element is StatefulElement ? element.state : null;
          if (state is! ScrollableState) continue;
          final position = state.position;
          if (!position.hasPixels || !position.hasContentDimensions) continue;
          final max = position.maxScrollExtent;
          if (!max.isFinite || position.pixels >= max - 0.5) continue;
          position.jumpTo(max);
          moved = true;
        }
        await tester.pump(const Duration(milliseconds: 150));
        if (!moved) break;
      }
      await tester.pump(const Duration(milliseconds: 400));
    } finally {
      FlutterError.onError = old;
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    return errors;
  }

  testWidgets('home open dyslexic 100%', (tester) async {
    final o = await pumpProbe(tester, const HomeScreen());
    expect(o, isEmpty);
  });

  testWidgets('home open dyslexic 150%', (tester) async {
    final o = await pumpProbe(tester, const HomeScreen(), textScale: 1.5);
    expect(o, isEmpty);
  });

  testWidgets('referral open dyslexic 100%', (tester) async {
    final o = await pumpProbe(tester, const ReferralScreen());
    expect(o, isEmpty);
  });

  Future<void> exerciseCustomization(WidgetTester tester) async {
    for (final tab in ['Tenue', 'Chapeau', 'Arme']) {
      final tabFinder = find.text(tab);
      if (tabFinder.evaluate().isEmpty) continue;
      await tester.ensureVisible(tabFinder);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(tabFinder, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
      // Défile jusqu'aux derniers éléments et en sélectionne un.
      final grid = find.byType(GridView).hitTestable();
      if (grid.evaluate().isEmpty) continue;
      await tester.drag(grid.first, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 400));
      final tiles = find.descendant(
          of: grid.first, matching: find.byType(GestureDetector));
      if (tiles.evaluate().isNotEmpty) {
        await tester.tap(tiles.last, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 400));
      }
    }
  }

  testWidgets('character customization open dyslexic 100%', (tester) async {
    final o = await pumpProbe(
      tester,
      const CharacterCustomizationScreen(),
      afterPump: () => exerciseCustomization(tester),
    );
    expect(o, isEmpty);
  });

  testWidgets('character customization open dyslexic 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      const CharacterCustomizationScreen(),
      textScale: 1.5,
      afterPump: () => exerciseCustomization(tester),
    );
    expect(o, isEmpty);
  });

  testWidgets('quick add sheet open dyslexic 100%', (tester) async {
    final o = await pumpProbe(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => ElevatedButton(
              onPressed: () => showQuickAddQuestSheet(context, ref),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      afterPump: () async {
        await tester.tap(find.text('open'));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    expect(o, isEmpty);
  });

  testWidgets('quick add sheet open dyslexic 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => ElevatedButton(
              onPressed: () => showQuickAddQuestSheet(context, ref),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      textScale: 1.5,
      afterPump: () async {
        await tester.tap(find.text('open'));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    expect(o, isEmpty);
  });

  final screens = <String, Widget Function()>{
    'quests': () => const QuestsScreen(),
    'calendar': () => const CalendarScreen(),
    'skills': () => const SkillsScreen(),
    'others': () => const OthersScreen(),
    'focus': () => const FocusModeScreen(),
    'shop': () => const ShopScreen(),
    'settings': () => const SettingsScreen(),
    'weekly summary': () => const WeeklySummaryScreen(),
    'streak milestones': () => const StreakMilestonesScreen(),
    'evening history': () => const EveningHistoryScreen(),
    'evening entry': () => const EveningEntryScreen(),
    'bets': () => const BetsScreen(),
    'leaderboard': () => const LeaderboardScreen(),
    'guilds': () => const GuildsScreen(),
    'create guild': () => const CreateGuildScreen(),
    'guild leaderboard': () => const GuildLeaderboardScreen(),
    'account link': () => const AccountLinkScreen(),
    'gdpr': () => const GdprScreen(),
    'ai': () => const AiScreen(),
    'share progress': () => const ShareProgressScreen(),
    'intro': () => const IntroScreen(),
    'language onboarding': () => const LanguageOnboardingScreen(),
    'update': () => const UpdateScreen(
          version: '1.2.3',
          downloadUrl: 'https://f-droid.org/packages/com.arcom.life_rpg/',
          releaseNotes: '- Correction de bugs\n- Amélioration de l\'interface',
        ),
  };

  // Variantes : grand texte, petit écran et langue à mots longs.
  const variants = <(String, double, Size, String)>[
    ('100%', 1.0, Size(360, 640), 'fr'),
    ('150%', 1.5, Size(360, 640), 'fr'),
    ('320 100%', 1.0, Size(320, 568), 'fr'),
    ('320 150%', 1.5, Size(320, 568), 'fr'),
    ('de 100%', 1.0, Size(360, 640), 'de'),
  ];
  for (final entry in screens.entries) {
    for (final (label, scale, size, code) in variants) {
      testWidgets('${entry.key} open dyslexic $label', (tester) async {
        final o = await pumpProbe(tester, entry.value(),
            textScale: scale, size: size, code: code);
        expect(o, isEmpty);
      });
    }
  }

  testWidgets('ai rempli open dyslexic 320 150%', (tester) async {
    final state = AiState(
      settings: AiSettings.forProvider(AiProvider.openAiCompatible),
      hasKey: true,
      suggestions: const [
        AiQuestSuggestion(
          title: 'Préparer un repas équilibré avec des légumes de saison',
          description:
              'Choisir trois légumes, les couper et cuisiner un plat simple pour toute la famille sans viande.',
          difficulty: Difficulty.legendary,
          category: 'Santé et bien-être au quotidien',
        ),
        AiQuestSuggestion(
          title: 'Faire une promenade de vingt minutes',
          description: 'Sortir prendre l\'air après le repas du soir.',
          difficulty: Difficulty.hard,
          category: 'Physique',
        ),
      ],
      verdict: AiVerdict.valid,
      reason:
          'Tu as bien décrit la sortie complète avec la durée et le lieu exact.',
      validationQuestId: 'q1',
    );
    final o = await pumpProbe(
      tester,
      const AiScreen(),
      textScale: 1.5,
      size: const Size(320, 568),
      aiState: state,
    );
    expect(o, isEmpty);
  });

  testWidgets('ai rempli allemand open dyslexic 320 150%', (tester) async {
    final state = AiState(
      settings: AiSettings.forProvider(AiProvider.gemini),
      hasKey: true,
      suggestions: const [
        AiQuestSuggestion(
          title: 'Ein gesundes Abendessen mit saisonalem Gemüse kochen',
          description:
              'Drei Gemüsesorten schneiden und ein einfaches Gericht für die ganze Familie kochen.',
          difficulty: Difficulty.medium,
          category: 'Gesundheit und Wohlbefinden',
        ),
      ],
      verdict: AiVerdict.valid,
      reason: 'Du hast den vollständigen Spaziergang mit Dauer beschrieben.',
      validationQuestId: 'q1',
    );
    final o = await pumpProbe(
      tester,
      const AiScreen(),
      textScale: 1.5,
      size: const Size(320, 568),
      code: 'de',
      aiState: state,
    );
    expect(o, isEmpty);
  });

  testWidgets('ai erreur longue open dyslexic 320 150%', (tester) async {
    final state = AiState(
      settings: AiSettings.forProvider(AiProvider.openAiCompatible),
      hasKey: true,
      errorKind: AiErrorKind.provider,
      errorDetail:
          'HTTP 401 : Incorrect API key provided. Check the key and the address of the server, then try again with a valid key.',
      retryAfterSeconds: 0,
    );
    final o = await pumpProbe(
      tester,
      const AiScreen(),
      textScale: 1.5,
      size: const Size(320, 568),
      aiState: state,
    );
    expect(o, isEmpty);
  });

  testWidgets('home 320 open dyslexic 100%', (tester) async {
    final o = await pumpProbe(tester, const HomeScreen(),
        size: const Size(320, 568));
    expect(o, isEmpty);
  });

  testWidgets('home allemand open dyslexic 100%', (tester) async {
    final o = await pumpProbe(tester, const HomeScreen(), code: 'de');
    expect(o, isEmpty);
  });

  testWidgets('referral 320 open dyslexic 100%', (tester) async {
    final o = await pumpProbe(tester, const ReferralScreen(),
        size: const Size(320, 568));
    expect(o, isEmpty);
  });

  testWidgets('referral allemand open dyslexic 100%', (tester) async {
    final o = await pumpProbe(tester, const ReferralScreen(), code: 'de');
    expect(o, isEmpty);
  });

  testWidgets('character customization 320 open dyslexic 100%',
      (tester) async {
    final o = await pumpProbe(
      tester,
      const CharacterCustomizationScreen(),
      size: const Size(320, 568),
      afterPump: () => exerciseCustomization(tester),
    );
    expect(o, isEmpty);
  });

  for (final v in const <(String, double, Size, String)>[
    ('320 100%', 1.0, Size(320, 568), 'fr'),
    ('de 100%', 1.0, Size(360, 640), 'de'),
    ('320 150%', 1.5, Size(320, 568), 'fr'),
  ]) {
    final (label, scale, size, code) = v;
    testWidgets('quick add sheet open dyslexic $label', (tester) async {
      final o = await pumpProbe(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () => showQuickAddQuestSheet(context, ref),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        textScale: scale,
        size: size,
        code: code,
        afterPump: () async {
          await tester.tap(find.text('open'));
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
      expect(o, isEmpty);
    });
  }

  testWidgets('quick add sheet étapes suivantes 320 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => ElevatedButton(
              onPressed: () => showQuickAddQuestSheet(context, ref),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      textScale: 1.5,
      size: const Size(320, 568),
      afterPump: () async {
        await tester.tap(find.text('open'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(find.byType(TextField), 'Ma quête');
        await tester.pump(const Duration(milliseconds: 200));
        for (var step = 0; step < 2; step++) {
          final button = find.widgetWithText(FilledButton, 'Enregistrer');
          await tester.ensureVisible(button);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(button, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 400));
        }
        expect(find.text('Créer'), findsOneWidget);
        final advanced = find.text('Options avancées');
        await tester.ensureVisible(advanced);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(advanced, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    expect(o, isEmpty);
  });

  for (final v in const <(String, double, Size)>[
    ('100%', 1.0, Size(360, 640)),
    ('320 150%', 1.5, Size(320, 568)),
  ]) {
    final (label, scale, size) = v;
    testWidgets('evening history edit dialog open dyslexic $label',
        (tester) async {
      final o = await pumpProbe(
        tester,
        const EveningHistoryScreen(),
        textScale: scale,
        size: size,
        afterPump: () async {
          final edit = find.byIcon(Icons.edit);
          await tester.ensureVisible(edit.first);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(edit.first);
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
      expect(o, isEmpty);
    });
  }

  testWidgets('add quest dialog open dyslexic 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showAddQuestDialog(context),
            child: const Text('open'),
          ),
        ),
      ),
      textScale: 1.5,
      afterPump: () async {
        await tester.tap(find.text('open'));
        await tester.pump(const Duration(milliseconds: 400));
        for (var i = 0; i < 2; i++) {
          final tile = find.byType(ExpansionTile).at(i);
          await tester.ensureVisible(tile);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(tile, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 400));
        }
      },
    );
    expect(o, isEmpty);
  });

  testWidgets('others data dialog open dyslexic 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      const OthersScreen(),
      textScale: 1.5,
      afterPump: () async {
        final card = find.text('DONNÉES ET CONFIDENTIALITÉ');
        await tester.ensureVisible(card);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(card);
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    expect(o, isEmpty);
  });

  for (final scale in [1.0, 1.5]) {
    testWidgets('shop preview open dyslexic ${(scale * 100).round()}%',
        (tester) async {
      final o = await pumpProbe(
        tester,
        const ShopScreen(),
        textScale: scale,
        afterPump: () async {
          final preview = find.byKey(const ValueKey('shop_preview_hat_1'));
          await tester.ensureVisible(preview);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(preview);
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
      expect(o, isEmpty);
    });
  }

  testWidgets('quests category tabs open dyslexic 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      const QuestsScreen(),
      textScale: 1.5,
      afterPump: () async {
        for (final label in ['DISCIPLINE', 'MENTAL', 'CRÉATIVITÉ']) {
          final tab = find.text(label);
          if (tab.evaluate().isEmpty) continue;
          await tester.ensureVisible(tab);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(tab, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 400));
        }
      },
    );
    expect(o, isEmpty);
  });

  testWidgets('guilds detail tabs open dyslexic 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      const GuildsScreen(),
      textScale: 1.5,
      afterPump: () async {
        for (final label in ['Membres', 'Quêtes', 'Journaux', 'Discussion']) {
          final popup = find.byType(PopupMenuButton<String>);
          if (popup.evaluate().isEmpty) break;
          await tester.tap(popup.first, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 400));
          final item = find.text(label);
          if (item.evaluate().isEmpty) continue;
          await tester.tap(item.last, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 500));
        }
      },
    );
    expect(o, isEmpty);
  });

  for (final v in const <(String, double, Size, String)>[
    ('360 100%', 1.0, Size(360, 640), 'fr'),
    ('360 150%', 1.5, Size(360, 640), 'fr'),
    ('320 100%', 1.0, Size(320, 568), 'fr'),
    ('320 150%', 1.5, Size(320, 568), 'fr'),
    ('320 150% de', 1.5, Size(320, 568), 'de'),
  ]) {
    final (label, scale, size, code) = v;
    testWidgets('home coffre ouvert open dyslexic $label', (tester) async {
      final o = await pumpProbe(
        tester,
        const HomeScreen(),
        textScale: scale,
        size: size,
        code: code,
        weeklyChestProgress: GameNotifier.weeklyChestTarget,
        weeklyChestClaimed: true,
      );
      expect(o, isEmpty);
    });
    testWidgets('home coffre prêt open dyslexic $label', (tester) async {
      final o = await pumpProbe(
        tester,
        const HomeScreen(),
        textScale: scale,
        size: size,
        code: code,
        weeklyChestProgress: GameNotifier.weeklyChestTarget,
      );
      expect(o, isEmpty);
    });
  }

  testWidgets('ouverture du coffre hebdomadaire open dyslexic 320 150%',
      (tester) async {
    final o = await pumpProbe(
      tester,
      const HomeScreen(),
      textScale: 1.5,
      size: const Size(320, 568),
      weeklyChestProgress: GameNotifier.weeklyChestTarget,
      afterPump: () async {
        final open = find.text('Ouvert');
        await tester.ensureVisible(open);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(open);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(CelebrationOverlay), findsOneWidget);
        await tester.tap(find.byType(CelebrationOverlay));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(find.byType(CelebrationOverlay), findsNothing);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Coffre ouvert cette semaine ✓'), findsOneWidget);
      },
    );
    expect(o, isEmpty);
  });

  testWidgets('home edit pseudo dialog open dyslexic 150%', (tester) async {
    final o = await pumpProbe(
      tester,
      const HomeScreen(),
      textScale: 1.5,
      afterPump: () async {
        await tester.tap(find.byIcon(Icons.edit).first);
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    expect(o, isEmpty);
  });

  for (final scale in [1.0, 1.5]) {
    testWidgets('celebration overlay open dyslexic ${(scale * 100).round()}%',
        (tester) async {
      final o = await pumpProbe(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => CelebrationOverlay(
                  title: 'Quête terminée !',
                  subtitle: '+ 50 pièces !',
                  onDismiss: () => Navigator.pop(context),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        textScale: scale,
        afterPump: () async {
          await tester.tap(find.text('open'));
          await tester.pump(const Duration(milliseconds: 600));
        },
      );
      expect(o, isEmpty);
    });
  }

  testWidgets('focus session success message open dyslexic 150%',
      (tester) async {
    final o = await pumpProbe(
      tester,
      const FocusModeScreen(),
      textScale: 1.5,
      afterPump: () async {
        await tester.tap(find.byType(ElevatedButton));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(seconds: 302));
        expect(
          find.text(
              'Session de concentration terminée ! Vous avez gagné 25 XP !'),
          findsOneWidget,
        );
      },
    );
    expect(o, isEmpty);
  });

  testWidgets('main navigation open dyslexic 150%', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.arcom.life_rpg/widget'),
            (call) async => null);
    addTearDown(() =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
                const MethodChannel('com.arcom.life_rpg/widget'), null));
    final o = await pumpProbe(tester, const MainNavigationScreen(),
        textScale: 1.5);
    expect(o, isEmpty);
  });
}
