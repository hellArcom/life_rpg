import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:life_rpg_dev/services/server_service.dart';
import 'package:life_rpg_dev/ui/screens/leaderboard_screen.dart';
import 'package:life_rpg_dev/ui/screens/share_progress_screen.dart';

/// Vérifie que les nouveaux écrans se construisent sans erreur : carte de
/// progression partageable et classement avec recherche.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  setUp(() {
    ServerService.httpClient = MockClient((req) async {
      if (req.url.path == '/api/v1/leaderboard/search') {
        return http.Response(
            jsonEncode({
              'results': [
                {
                  'username': 'Bob',
                  'level': 3,
                  'xp': 120,
                  'streak': 2,
                  'rank': 57,
                  'user_id': 9,
                }
              ],
              'total': 1,
            }),
            200);
      }
      if (req.url.path == '/api/v1/leaderboard') {
        return http.Response(
            jsonEncode({
              'leaderboard': [
                {'username': 'Alice', 'level': 5, 'xp': 500, 'streak': 4, 'rank': 1}
              ],
              'total': 1,
            }),
            200);
      }
      return http.Response('{}', 200);
    });
  });

  testWidgets('la carte de progression s\'affiche avec ses actions',
      (tester) async {
    // Écran assez haut pour que la carte et les boutons soient visibles.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: ShareProgressScreen()),
    ));
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.textContaining('LIFE RPG'), findsOneWidget);
    expect(find.text('Héros'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
  });

  testWidgets('le classement liste tout le monde et cherche un joueur',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: LeaderboardScreen()),
    ));
    // Laisse les appels de plateforme simulés (stockage sécurisé) et le
    // MockClient se terminer en asynchrone réel, puis rend la frame.
    Future<void> settle(Finder finder) async {
      for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle(find.text('Alice'));
    expect(tester.takeException(), isNull);
    expect(find.text('Alice'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'bob');
    await tester.pump(const Duration(milliseconds: 500));
    await settle(find.text('Bob'));

    expect(tester.takeException(), isNull);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('57'), findsOneWidget);
  });
}
