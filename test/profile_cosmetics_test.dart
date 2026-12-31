import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/ui/screens/character_customization_screen.dart';
import 'package:life_rpg_dev/ui/screens/home_screen.dart';
import 'package:life_rpg_dev/ui/screens/share_progress_screen.dart';
import 'package:life_rpg_dev/ui/widgets/profile_cosmetics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('une pièce de niveau se débloque au niveau, pas avant', () {
    expect(UserProfile(uid: 'u', pseudo: 'p', level: 4).hasPart('weapon_1'),
        isFalse);
    expect(UserProfile(uid: 'u', pseudo: 'p', level: 5).hasPart('weapon_1'),
        isTrue);
    expect(UserProfile(uid: 'u', pseudo: 'p', level: 99).hasPart('weapon_3'),
        isFalse, reason: 'une pièce payante reste à acheter');
  });

  test('une ancienne sauvegarde reçoit les défauts et ses titres achetés', () {
    final old = {
      'uid': 'u',
      'pseudo': 'p',
      'badgeIds': ['title_Sage Ancien'],
      'characterParts': {'skin': 'skin_2'},
      'unlockedCharacterParts': ['skin_2'],
    };
    final once = UserProfile.fromJson(old);
    final twice = UserProfile.fromJson(once.toJson());
    for (final user in [once, twice]) {
      expect(user.characterParts['skin'], 'skin_2');
      expect(user.characterParts['weapon'], 'weapon_0');
      expect(user.characterParts['background'], 'bg_0');
      expect(user.hasPart('title_sage'), isTrue);
      expect(user.displayTitle, user.currentTitle);
      expect(user.unlockedCharacterParts.toSet().length,
          user.unlockedCharacterParts.length);
    }
  });

  testWidgets('les nouveaux onglets et un profil décoré s\'affichent',
      (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);
    notifier.addCoins(2000);
    for (final id in ['frame_3', 'bg_4', 'title_slayer', 'armor_4']) {
      expect(notifier.buyItem(id), isTrue, reason: id);
    }

    for (final screen in const <Widget>[
      HomeScreen(),
      ShareProgressScreen(),
      CharacterCustomizationScreen(),
    ]) {
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: screen),
      ));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: '$screen');
      expect(find.byType(ProfileAvatar), findsOneWidget, reason: '$screen');
    }

    final tabs = DefaultTabController.of(tester.element(find.byType(TabBar)));
    for (var i = 8; i < tabs.length; i++) {
      tabs.animateTo(i);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: 'onglet $i');
    }

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  group('export / import', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('life_rpg_cosmetics');
      Hive.init(dir.path);
      await Hive.openBox('game_data');
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    // La sauvegarde est différée de 500 ms.
    Future<void> saved() =>
        Future<void>.delayed(const Duration(milliseconds: 700));

    test('les achats et les pièces équipées survivent à l\'export/import',
        () async {
      final source = ProviderContainer();
      addTearDown(source.dispose);
      final notifier = source.read(gameProvider.notifier);
      notifier.addCoins(2000);
      const bought = [
        'outfit_8', 'armor_4', 'weapon_3', 'frame_4', 'bg_3', 'title_sage',
      ];
      for (final id in bought) {
        expect(notifier.buyItem(id), isTrue, reason: id);
      }
      await saved();
      final before = source.read(gameProvider).user;
      final exported = notifier.exportData();

      await Hive.box('game_data').clear();
      final target = ProviderContainer();
      addTearDown(target.dispose);
      final imported = target.read(gameProvider.notifier);
      expect(target.read(gameProvider).user.hasPart('armor_4'), isFalse);
      imported.importData(exported);
      await saved();

      final after = target.read(gameProvider).user;
      expect(after.characterParts, before.characterParts);
      expect(after.unlockedCharacterParts.toSet(),
          before.unlockedCharacterParts.toSet());
      expect(after.badgeIds, before.badgeIds);
      expect(after.coins, before.coins);
      expect(after.displayTitle, 'Sage Ancien');
      for (final id in bought) {
        expect(imported.buyItem(id), isFalse, reason: 'déjà possédé : $id');
      }
    });

    test('un export d\'une version précédente s\'importe sans perte', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameProvider.notifier);
      notifier.importData(jsonEncode({
        'dataVersion': 1,
        'user': {
          'uid': 'u',
          'pseudo': 'Ancien',
          'coins': 1000,
          'badgeIds': ['title_Légende Vivante'],
          'characterParts': {'skin': 'skin_3', 'hat': 'hat_1'},
          'unlockedCharacterParts': ['skin_3', 'hat_1'],
        },
        'shopItems': [
          {
            'id': 'title_legend',
            'name': 'Titre: Légende Vivante',
            'description': 'Titre exclusif',
            'icon': '🏆',
            'cost': 300,
            'type': 'title',
            'value': 'Légende Vivante',
          },
        ],
      }));

      final state = container.read(gameProvider);
      expect(state.user.pseudo, 'Ancien');
      expect(state.user.coins, 1000);
      expect(state.user.characterParts['hat'], 'hat_1');
      expect(state.user.characterParts['frame'], 'frame_0');
      expect(state.user.hasPart('title_legend'), isTrue);
      expect(state.shopItems.map((i) => i.id), contains('weapon_3'));
      expect(notifier.buyItem('title_legend'), isFalse);
      notifier.selectCharacterPart('title_legend');
      expect(container.read(gameProvider).user.displayTitle, 'Légende Vivante');
    });
  });

  test('achat d\'un titre : or débité, équipé, gardé après export/import', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);
    notifier.addCoins(500);
    final before = container.read(gameProvider).user.coins;

    expect(notifier.buyItem('title_legend'), isTrue);
    var user = container.read(gameProvider).user;
    expect(user.coins, before - 300);
    expect(user.displayTitle, 'Légende Vivante');
    expect(user.badgeIds, contains('title_Légende Vivante'));

    expect(notifier.buyItem('title_legend'), isFalse);
    expect(container.read(gameProvider).user.coins, before - 300);

    final restored = UserProfile.fromJson(user.toJson());
    expect(restored.displayTitle, 'Légende Vivante');

    notifier.selectCharacterPart('title_0');
    user = container.read(gameProvider).user;
    expect(user.displayTitle, user.currentTitle);
  });
}
