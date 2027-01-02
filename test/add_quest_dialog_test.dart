import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/ui/widgets/add_quest_dialog.dart';
import 'package:life_rpg_dev/ui/widgets/quick_add_quest_sheet.dart';

/// Le bug d'écran rouge venait de la section « Vérification auto » du dialogue
/// d'ajout de quête : choisir une valeur faisait planter la reconstruction.
void main() {
  testWidgets('choisir une vérification auto ne plante pas', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => showAddQuestDialog(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Déplie la section « Auto check ».
    await tester.tap(find.text('Auto check').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Ouvre le menu puis choisit « Steps ».
    await tester.tap(find.byType(DropdownButtonFormField<QuestVerification>));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Pedometer (steps)').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // La cible apparaît une fois la valeur choisie.
    await tester.enterText(find.byType(TextFormField).last, '500');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Changer de valeur une seconde fois doit aussi fonctionner.
    await tester.tap(find.byType(DropdownButtonFormField<QuestVerification>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPS (meters)').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('une vérification auto sans objectif bloque la création',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final before = container.read(gameProvider).quests.length;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showAddQuestDialog(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Marcher');
    await tester.tap(find.text('Auto check').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<QuestVerification>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedometer (steps)').last);
    await tester.pumpAndSettle();

    // Sans objectif : rien n'est créé, un message explique pourquoi.
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(container.read(gameProvider).quests.length, before);
    expect(
      find.text('Set a target above 0 for the auto check.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Avec un objectif : la quête est créée.
    await tester.enterText(find.byType(TextFormField).last, '500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(container.read(gameProvider).quests.length, before + 1);
    expect(container.read(gameProvider).quests.first.verifyTarget, 500);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('temps d\'écran sans paquet d\'appli : création bloquée',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final before = container.read(gameProvider).quests.length;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showAddQuestDialog(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Temps écran');
    await tester.tap(find.text('Auto check').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<QuestVerification>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Screen time (minutes)').last);
    await tester.pumpAndSettle();

    // Objectif rempli mais paquet vide : rien n'est créé.
    await tester.enterText(find.byType(TextFormField).at(2), '30');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(container.read(gameProvider).quests.length, before);
    expect(
      find.text('Enter the app package for the auto check.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Avec le paquet : la quête est créée avec le bon paquet.
    await tester.enterText(find.byType(TextFormField).at(3), 'com.duolingo');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    final quests = container.read(gameProvider).quests;
    expect(quests.length, before + 1);
    expect(quests.first.verification, QuestVerification.screenTime);
    expect(quests.first.verifyTarget, 30);
    expect(quests.first.verifyApp, 'com.duolingo');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Créer marche quand l\'écran qui a ouvert le dialogue est démonté',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final before = container.read(gameProvider).quests.length;

    // L'écran qui ouvre le dialogue peut disparaître (feuille rapide fermée,
    // onglet changé) : le dialogue doit continuer à fonctionner.
    final showOpener = ValueNotifier<bool>(true);
    addTearDown(showOpener.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: showOpener,
            builder: (context, visible, _) => Scaffold(
              body: Center(
                child: visible
                    ? ElevatedButton(
                        onPressed: () => showAddQuestDialog(context),
                        child: const Text('open'),
                      )
                    : const SizedBox(),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    showOpener.value = false;
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'Quest test');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    // Laisse passer la sauvegarde différée (500 ms) du provider.
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    final quests = container.read(gameProvider).quests;
    expect(quests.length, before + 1);
    expect(quests.last.title, 'Quest test');
  });

  testWidgets(
      'passer aux options avancées depuis la création rapide garde le titre',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () => showQuickAddQuestSheet(context, ref),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ma quête');
    await tester.pump();

    await tester.tap(find.text('Advanced options'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Le dialogue complet s'ouvre avec le titre déjà saisi.
    expect(find.byType(TextFormField), findsWidgets);
    expect(find.text('Ma quête'), findsOneWidget);
  });
}
