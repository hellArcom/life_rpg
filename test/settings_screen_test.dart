import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/providers/settings_provider.dart';
import 'package:life_rpg_dev/ui/screens/settings_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Vérifie les deux nouveaux réglages : heure de fin de journée libre et
/// police adaptée à la dyslexie.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Life RPG',
      packageName: 'com.arcom.life_rpg',
      version: '1.0.1',
      buildNumber: '12',
      buildSignature: '',
    );
  });

  testWidgets('fin de journée à 12 h et activation de la police dyslexie',
      (tester) async {
    // Écran assez haut pour que tous les réglages soient visibles.
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Ouvre le choix de fin de journée puis « Choisir une autre heure… ».
    await tester.tap(find.text('Day end'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose another time…'));
    await tester.pumpAndSettle();

    // Choisit 12 h dans la grille des 24 heures.
    await tester.tap(find.text('At 12:00'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).dayEndHour, 12);
    expect(find.text('At 12:00'), findsOneWidget);

    // Active la police OpenDyslexic.
    final tile = find.widgetWithText(ListTile, 'Dyslexia-friendly font');
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: tile, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).dyslexiaMode, isTrue);
    expect(find.text('Enabled'), findsWidgets);

    // Laisse les éventuels minuteurs de sauvegarde se terminer.
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('la ligne Version reste au-dessus de la barre de navigation',
      (tester) async {
    // Écran court avec un inset bas de 48 px, comme une barre Android à
    // trois boutons en mode edge-to-edge.
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const bottomInset = 48.0;
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: const SettingsScreen(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(bottom: bottomInset),
            ),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Défile jusqu'en bas de la liste.
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();

    final version = find.textContaining('1.0.1');
    expect(version, findsOneWidget);
    final screenHeight = tester.view.physicalSize.height;
    expect(
      tester.getRect(version).bottom,
      lessThanOrEqualTo(screenHeight - bottomInset),
    );
  });
}
