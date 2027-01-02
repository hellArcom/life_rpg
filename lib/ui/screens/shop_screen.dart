import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/translations.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/character_preview.dart';
import '../widgets/profile_cosmetics.dart';

bool _alreadyOwned(ShopItem item, UserProfile user) {
  final partId = item.partId;
  if (partId != null) return user.hasPart(partId);
  if (item.type == 'title' && item.value != null) {
    return user.badgeIds.contains('title_${item.value}');
  }
  return false;
}

String _itemName(Translations t, ShopItem item) {
  final translated = t.translateShopItemName(item.id);
  return translated.isNotEmpty ? translated : item.name;
}

String _itemDesc(Translations t, ShopItem item) {
  final translated = t.translateShopItemDesc(item.id);
  return translated.isNotEmpty ? translated : item.description;
}

Widget _ownedBadge(Translations t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.green.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green),
      ),
      child: Text(
        t.owned,
        style: const TextStyle(
          color: Colors.green,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );

class ShopScreen extends ConsumerWidget {
  const ShopScreen({super.key});

  Future<void> _showPreview(BuildContext context, ShopItem item) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ShopItemPreviewSheet(item: item),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final gameState = ref.watch(gameProvider);
    final shopItems = gameState.shopItems;
    final user = gameState.user;

    return Scaffold(
      appBar: AppBar(
        title: Text(t.shop),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('💰', style: TextStyle(fontSize: 20)),
                const SizedBox(width: 4),
                Text('${user.coins}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
          ),
        ],
      ),
      body: ListView.builder(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: shopItems.length,
        itemBuilder: (context, index) {
          final item = shopItems[index];
          final owned = _alreadyOwned(item, user);
          final canAfford = user.coins >= item.cost;
          final displayName = _itemName(t, item);
          final displayDesc = _itemDesc(t, item);
          return Card(
            key: ValueKey(item.id),
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.icon, style: const TextStyle(fontSize: 32)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          displayDesc,
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        // Aperçu puis achat sur des lignes séparées : côte
                        // à côte, le bouton d'achat débordait à droite avec
                        // un grand texte OpenDyslexic.
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: ValueKey('shop_preview_${item.id}'),
                            onPressed: () => _showPreview(context, item),
                            icon: const Icon(Icons.visibility_outlined,
                                size: 16),
                            label: Text(t.shopPreview),
                            style: TextButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              minimumSize: const Size(0, 32),
                              tapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (owned)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _ownedBadge(t),
                          )
                        else
                          Align(
                            alignment: Alignment.centerLeft,
                            child: ElevatedButton(
                              onPressed: canAfford
                                  ? () => ref
                                      .read(gameProvider.notifier)
                                      .buyItem(item.id)
                                  : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: canAfford ? Colors.amber : null,
                                foregroundColor: canAfford ? Colors.black : null,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                minimumSize: const Size(0, 36),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              // ScaleDown : avec un grand texte, le prix
                              // dépasse légèrement la largeur du bouton.
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text('💰',
                                        style: TextStyle(fontSize: 14)),
                                    const SizedBox(width: 4),
                                    Text('${item.cost}'),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Aperçu d'un article : le personnage porte la pièce (vêtement, chapeau,
/// lunettes…), ou une carte montre le titre, le boost ou le gel acheté.
class _ShopItemPreviewSheet extends ConsumerWidget {
  final ShopItem item;

  const _ShopItemPreviewSheet({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final user = ref.watch(gameProvider).user;
    final settings = ref.watch(settingsProvider);
    final owned = _alreadyOwned(item, user);
    final canAfford = user.coins >= item.cost;
    final name = _itemName(t, item);
    final desc = _itemDesc(t, item);
    final theme = Theme.of(context);

    final previewParts = Map<String, String>.from(user.characterParts);
    final part = item.partId == null
        ? null
        : UserProfile.allParts.where((p) => p.id == item.partId).firstOrNull;
    if (part != null) previewParts[part.category] = part.id;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          key: ValueKey('shop_preview_sheet_${item.id}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildVisual(context, t, user, settings, previewParts, part),
            const SizedBox(height: 16),
            Text(
              name,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(desc,
                textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
            if (part != null && !owned) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.visibility,
                      size: 15, color: Colors.tealAccent),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      t.previewHint,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.tealAccent),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            if (owned)
              _ownedBadge(t)
            else
              ElevatedButton.icon(
                key: ValueKey('shop_preview_buy_${item.id}'),
                onPressed: canAfford
                    ? () => ref.read(gameProvider.notifier).buyItem(item.id)
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: canAfford ? Colors.amber : null,
                  foregroundColor: canAfford ? Colors.black : null,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                icon: const Text('💰'),
                label: Text('${t.buy} · ${item.cost}'),
              ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(t.previewClose),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisual(
    BuildContext context,
    Translations t,
    UserProfile user,
    SettingsState settings,
    Map<String, String> previewParts,
    CharacterPartDefinition? part,
  ) {
    if (item.type == 'title' || part?.category == 'title') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.amber, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(item.icon, style: const TextStyle(fontSize: 44)),
            const SizedBox(height: 4),
            Text(
              (part != null
                      ? t.get('part_${part.id}')
                      : item.value ?? _itemName(t, item))
                  .toUpperCase(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
                color: Colors.amber,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              user.pseudo,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (part != null &&
        const {'frame', 'background'}.contains(part.category)) {
      final background = profileBackground(previewParts);
      return Container(
        width: 240,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ProfileAvatar(
              parts: previewParts,
              size: 120,
              glow: Theme.of(context).colorScheme.primary,
              hue: settings.characterHue,
            ),
            const SizedBox(height: 8),
            Text(
              user.pseudo,
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: background == null ? null : Colors.white),
            ),
            Text(
              profileTitleText(t, user).toUpperCase(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: Colors.amber),
            ),
          ],
        ),
      );
    }

    if (part != null) {
      return Container(
        width: 200,
        height: 200,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.35),
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
              Colors.transparent,
            ],
          ),
        ),
        child: CharacterPreview(
          parts: previewParts,
          size: 180,
          hue: settings.characterHue,
          mood:
              user.comboDays > 0 ? CharacterMood.happy : CharacterMood.neutral,
        ),
      );
    }

    return Container(
      width: 150,
      height: 150,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            Colors.amber.withValues(alpha: 0.35),
            Colors.amber.withValues(alpha: 0.06),
            Colors.transparent,
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(item.icon, style: const TextStyle(fontSize: 64)),
            ),
          ),
          if (item.type == 'boost')
            const Text(
              '×2 XP',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: Colors.amber),
            ),
        ],
      ),
    );
  }
}
