import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/ui/widgets/add_quest_dialog.dart';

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
                  onPressed: () => showAddQuestDialog(context, ref),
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
}
