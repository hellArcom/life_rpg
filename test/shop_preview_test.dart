import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/translations.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/providers/settings_provider.dart';
import 'package:life_rpg_dev/ui/screens/shop_screen.dart';
import 'package:life_rpg_dev/ui/widgets/character_preview.dart';

class _EnglishSettingsNotifier extends SettingsNotifier {
  @override
  SettingsState build() =>
      SettingsState(locale: const Locale('en'), languageChosen: true);
}

ProviderContainer _container() => ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(() => _EnglishSettingsNotifier()),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Boutique — catalogue et achat', () {
    test('chaque pièce payante du personnage est vendue en boutique', () {
      final container = _container();
      addTearDown(container.dispose);
      final shop = container.read(gameProvider).shopItems;
      final sold = {
        for (final item in shop.where((i) => i.type == 'character_part'))
          item.value,
      };

      for (final part in UserProfile.allParts.where((p) => p.cost > 0)) {
        expect(
          sold,
          contains(part.id),
          reason:
              '${part.id} (${part.label}) a un prix mais n\'est pas dans la boutique',
        );
      }
      expect(sold, containsAll(['acc_1', 'acc_2', 'hat_2']));

      for (final item in shop.where((i) => i.type == 'character_part')) {
        final part =
            UserProfile.allParts.where((p) => p.id == item.value).firstOrNull;
        expect(part, isNotNull, reason: item.id);
        expect(item.cost, part!.cost, reason: item.id);
        for (final lang in Translations.allLanguages.keys) {
          final t = Translations(Translations.allLanguages[lang]!);
          expect(t.translateShopItemName(item.id), isNotEmpty,
              reason: 'nom ${item.id} en $lang');
          expect(t.translateShopItemDesc(item.id), isNotEmpty,
              reason: 'description ${item.id} en $lang');
        }
      }
    });

    test('la fusion garde les articles existants et personnalisés', () {
      final defaults = [
        ShopItem(
            id: 'hat_1',
            name: 'Casquette Rouge',
            description: 'Une casquette stylée',
            icon: '🧢',
            cost: 50,
            type: 'character_part',
            value: 'hat_1'),
        ShopItem(
            id: 'acc_1',
            name: 'Lunettes',
            description: 'Des lunettes élégantes',
            icon: '👓',
            cost: 60,
            type: 'character_part',
            value: 'acc_1'),
      ];
      final saved = [
        ShopItem(
            id: 'hat_1',
            name: 'Casquette Rouge',
            description: 'Prix personnalisé',
            icon: '🧢',
            cost: 45,
            type: 'character_part',
            value: 'hat_1'),
        ShopItem(
            id: 'custom_1',
            name: 'Perso',
            description: 'Article importé',
            icon: '⭐',
            cost: 10,
            type: 'title',
            value: 'Perso'),
      ];

      final merged = mergeDefaultShopItems(saved, defaults);
      expect(merged.map((i) => i.id).toList(), ['hat_1', 'acc_1', 'custom_1']);
      expect(merged.first.cost, 45);
      expect(merged[1].value, 'acc_1');
      expect(mergeDefaultShopItems(merged, defaults).map((i) => i.id).toList(),
          ['hat_1', 'acc_1', 'custom_1']);
    });

    test('acheter les lunettes les débloque et les équipe', () {
      final container = _container();
      addTearDown(container.dispose);
      final notifier = container.read(gameProvider.notifier);
      final beforeCoins = container.read(gameProvider).user.coins;

      notifier.addCoins(100, save: false);
      expect(container.read(gameProvider).user.hasPart('acc_1'), isFalse);
      expect(notifier.buyItem('acc_1'), isTrue);

      final user = container.read(gameProvider).user;
      expect(user.coins, beforeCoins + 100 - 60);
      expect(user.hasPart('acc_1'), isTrue);
      expect(user.partId('acc'), 'acc_1');
      expect(notifier.buyItem('acc_1'), isFalse);
    });
  });

  group('Boutique — aperçu', () {
    testWidgets('l\'aperçu des lunettes montre le personnage les porter',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = _container();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ShopScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final previewButton = find.byKey(const ValueKey('shop_preview_acc_1'));
      await tester.scrollUntilVisible(
        previewButton,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(previewButton);
      // Le personnage a une animation de respiration infinie : pas de
      // pumpAndSettle, on laisse juste la feuille s'ouvrir.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);

      final character =
          tester.widget<CharacterPreview>(find.byType(CharacterPreview));
      expect(character.parts['acc'], 'acc_1');
      expect(find.byKey(const ValueKey('shop_preview_sheet_acc_1')),
          findsOneWidget);
      expect(find.text('Glasses'), findsWidgets);
      expect(
          find.byKey(const ValueKey('shop_preview_buy_acc_1')), findsOneWidget);

      // Achat depuis l'aperçu : l'article devient possédé.
      container.read(gameProvider.notifier).addCoins(100, save: false);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('shop_preview_buy_acc_1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(container.read(gameProvider).user.hasPart('acc_1'), isTrue);
      expect(container.read(gameProvider).user.partId('acc'), 'acc_1');
      expect(
          find.byKey(const ValueKey('shop_preview_buy_acc_1')), findsNothing);
      expect(find.text('Owned ✓'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    testWidgets('l\'aperçu d\'un boost et d\'un titre s\'ouvre et se ferme',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = _container();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ShopScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final boostButton = find.byKey(const ValueKey('shop_preview_boost_x2'));
      await tester.scrollUntilVisible(
        boostButton,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(boostButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shop_preview_sheet_boost_x2')),
          findsOneWidget);
      expect(find.text('×2 XP'), findsOneWidget);
      expect(find.byType(CharacterPreview), findsNothing);

      await tester.tap(find.text('Close preview'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shop_preview_sheet_boost_x2')),
          findsNothing);

      final titleButton =
          find.byKey(const ValueKey('shop_preview_title_legend'));
      await tester.scrollUntilVisible(
        titleButton,
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(titleButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shop_preview_sheet_title_legend')),
          findsOneWidget);
      expect(find.text('LÉGENDE VIVANTE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('l\'aperçu du gel ×3 ne déborde pas', (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = _container();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ShopScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final freezeButton = find.byKey(const ValueKey('shop_preview_freeze_3'));
      await tester.scrollUntilVisible(
        freezeButton,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(freezeButton);
      await tester.pumpAndSettle();
      await tester.tap(freezeButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shop_preview_sheet_freeze_3')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
