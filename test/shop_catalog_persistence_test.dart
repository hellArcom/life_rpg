import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:life_rpg_dev/core/offline_manager.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';

/// Vérifie qu'une ancienne sauvegarde (fichier Hive ou import JSON) reçoit
/// les articles ajoutés à la boutique (Lunettes, Masque, Chapeau).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Box box;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('liferpg_shop_test_');
    Hive.init(tempDir.path);
    box = await Hive.openBox('game_data');
  });

  tearDown(() async {
    await box.clear();
  });

  tearDownAll(() async {
    await box.close();
    await Hive.deleteBoxFromDisk('game_data');
    await tempDir.delete(recursive: true);
  });

  Map<String, dynamic> oldSave(String pseudo, {int coins = 0}) {
    final oldShop = [
      ShopItem(
        id: 'hat_1',
        name: 'Casquette Rouge',
        description: 'Une casquette stylée',
        icon: '🧢',
        cost: 50,
        type: 'character_part',
        value: 'hat_1',
      ),
    ];
    return GameState.fromJson({
      'user': UserProfile(
        uid: '1',
        pseudo: pseudo,
        level: 12,
        coins: coins,
        unlockedCharacterParts: const ['skin_1', 'hat_0', 'acc_0'],
      ).toJson(),
      'shopItems': oldShop.map((s) => s.toJson()).toList(),
    }).toJson();
  }

  test('le chargement d\'une ancienne sauvegarde ajoute les nouveaux articles',
      () async {
    await OfflineManager.saveData('game_data', oldSave('Ancien', coins: 77));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final state = container.read(gameProvider);
    final ids = state.shopItems.map((i) => i.id).toList();

    expect(ids, containsAll(['hat_1', 'acc_1', 'acc_2', 'hat_2']));
    expect(ids.where((id) => id == 'acc_1').length, 1);
    expect(state.user.pseudo, 'Ancien');
    expect(state.user.coins, 77);
    expect(state.user.characterParts['acc'], 'acc_0');
    expect(state.user.unlockedCharacterParts, contains('acc_0'));

    // Le catalogue complété est enregistré dans Hive.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final saved = OfflineManager.getData('game_data') as Map<String, dynamic>;
    final savedIds =
        (saved['shopItems'] as List).map((e) => (e as Map)['id']).toSet();
    expect(savedIds, containsAll(['acc_1', 'acc_2', 'hat_2']));
  });

  test('importData complète aussi le catalogue', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);

    notifier.importData(jsonEncode(oldSave('Importé', coins: 42)));

    final state = container.read(gameProvider);
    final ids = state.shopItems.map((i) => i.id).toList();
    expect(state.user.pseudo, 'Importé');
    expect(state.user.coins, 42);
    expect(ids, containsAll(['hat_1', 'acc_1', 'acc_2', 'hat_2']));
    expect(ids.where((id) => id == 'acc_1').length, 1);
  });
}
