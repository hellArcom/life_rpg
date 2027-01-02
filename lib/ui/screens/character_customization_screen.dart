import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../../core/translations.dart';
import '../widgets/character_preview.dart';
import '../widgets/profile_cosmetics.dart';

class CharacterCustomizationScreen extends ConsumerStatefulWidget {
  const CharacterCustomizationScreen({super.key});

  @override
  ConsumerState<CharacterCustomizationScreen> createState() =>
      _CharacterCustomizationScreenState();
}

class _CharacterCustomizationScreenState
    extends ConsumerState<CharacterCustomizationScreen> {
  static const _categoryTabs = [
    'skin', 'hair', 'eyes', 'brow', 'mouth', 'outfit', 'hat', 'acc',
    'armor', 'weapon', 'frame', 'background', 'title',
  ];

  /// Parties seulement regardées : elles changent l'aperçu, jamais la
  /// sauvegarde. Une partie verrouillée ne peut donc pas être équipée.
  final Map<String, String> _preview = {};

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);
    final user = ref.watch(gameProvider).user;
    final notifier = ref.read(gameProvider.notifier);
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final previewParts = <String, String>{
      ...user.characterParts,
      ..._preview,
    };
    final textScaler = MediaQuery.textScalerOf(context);
    // Cases plus hautes pour le libellé et l'état (« Équipé », « Aperçu ») :
    // un ratio fixe débordait en bas avec la police OpenDyslexic.
    final labelLine = textScaler.scale(11) * 1.3;
    final tileHeight = 48 + 8 + 4 * labelLine + 20;
    final crossAxisCount = textScaler.scale(1.0) > 1.25 ? 2 : 3;

    return DefaultTabController(
      length: _categoryTabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.customize),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: _categoryTabs.map((cat) => Tab(text: _catLabel(cat, t))).toList(),
          ),
        ),
        body: Column(
          children: [
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: profileBackground(previewParts),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProfileAvatar(
                    parts: previewParts,
                    size: 120,
                    glow: Theme.of(context).colorScheme.primary,
                    hue: settings.characterHue,
                    mood: user.comboDays > 0
                        ? CharacterMood.happy
                        : CharacterMood.neutral,
                  ),
                  Text(
                    profileTitleText(t, user, previewParts).toUpperCase(),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: Colors.amber),
                  ),
                ],
              ),
            ),
            if (_preview.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Row(
                  children: [
                    const Icon(Icons.visibility, size: 16, color: Colors.tealAccent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.previewHint,
                        style: const TextStyle(fontSize: 11, color: Colors.tealAccent),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(_preview.clear),
                      child: Text(t.previewClose),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Icon(Icons.palette, size: 18),
                  ),
                  const SizedBox(width: 8),
                  // Libellé au-dessus du curseur : côte à côte, un grand
                  // texte OpenDyslexic poussait le curseur hors de la ligne.
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.characterColor,
                            style: const TextStyle(fontSize: 12)),
                        Slider(
                          value: settings.characterHue,
                          min: 0,
                          max: 360,
                          onChanged: settingsNotifier.setCharacterHue,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: TabBarView(
                children: _categoryTabs.map((cat) {
                  final parts = UserProfile.allParts.where((p) => p.category == cat).toList();
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: GridView.builder(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.paddingOf(context).bottom,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        mainAxisExtent: tileHeight,
                      ),
                      itemCount: parts.length,
                      itemBuilder: (context, index) {
                        final part = parts[index];
                        final isUnlocked = user.hasPart(part.id);
                        final isSelected = user.partId(cat) == part.id && !_preview.containsKey(cat);
                        final isPreviewed = _preview[cat] == part.id;
                        final canUnlock = user.canUnlockPart(part.id);

                        return GestureDetector(
                          onTap: () {
                            if (isUnlocked) {
                              setState(() => _preview.remove(cat));
                              if (!isSelected) {
                                notifier.selectCharacterPart(part.id);
                              }
                            } else {
                              // Aperçu seul : la partie verrouillée n'est
                              // jamais enregistrée ni équipée.
                              setState(() => _preview[cat] = part.id);
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? Colors.amber.withValues(alpha: 0.15)
                                  : isPreviewed
                                      ? Colors.tealAccent.withValues(alpha: 0.12)
                                      : Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? Colors.amber
                                    : isPreviewed
                                        ? Colors.tealAccent
                                        : isUnlocked
                                            ? Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withValues(alpha: 0.24)
                                            : Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withValues(alpha: 0.10),
                                width: isSelected || isPreviewed ? 2 : 1,
                              ),
                            ),
                            child: Stack(
                              children: [
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: _partIcon(context, part, isUnlocked),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _partLabel(part, t),
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.3,
                                        fontWeight: FontWeight.bold,
                                        color: isUnlocked ? Colors.white : Colors.white54,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    if (isSelected)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.amber.withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          t.equipped,
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 11, height: 1.3, color: Colors.amber),
                                        ),
                                      )
                                    else if (isPreviewed)
                                      Text(
                                        t.previewLocked,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11, height: 1.3, color: Colors.tealAccent),
                                      )
                                    else if (isUnlocked)
                                      Text(
                                        t.equip,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11, height: 1.3, color: Colors.cyan),
                                      )
                                    else if (part.cost > 0)
                                      Text(
                                        '${part.cost} 🪙',
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11, height: 1.3, color: Colors.amber),
                                      )
                                    else
                                      Text(
                                        '${t.levelRequired} ${part.unlockLevel}',
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 11,
                                            height: 1.3,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant),
                                      ),
                                  ],
                                ),
                                if (!isUnlocked)
                                  Positioned(
                                    top: 8,
                                    right: 8,
                                    child: Icon(
                                      canUnlock ? Icons.lock_open : Icons.lock,
                                      size: 16,
                                      color: canUnlock ? Colors.amber : Colors.white24,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _partLabel(CharacterPartDefinition part, Translations t) {
    final key = 'part_${part.id}';
    final localized = t.get(key);
    return localized == key ? part.label : localized;
  }

  String _catLabel(String cat, Translations t) {
    switch (cat) {
      case 'skin': return t.skinCategory;
      case 'hair': return t.hairCategory;
      case 'eyes': return t.eyesCategory;
      case 'brow': return t.browCategory;
      case 'mouth': return t.mouthCategory;
      case 'outfit': return t.outfitCategory;
      case 'hat': return t.hatCategory;
      case 'acc': return t.accCategory;
      case 'armor': return t.armorCategory;
      case 'weapon': return t.weaponCategory;
      case 'frame': return t.frameCategory;
      case 'background': return t.backgroundCategory;
      case 'title': return t.titleCategory;
      default: return cat;
    }
  }

  Widget _partIcon(BuildContext context, CharacterPartDefinition part, bool isUnlocked) {
    // Cadres, fonds et titres n'ont pas de sprite.
    if (const {'frame', 'background', 'title'}.contains(part.category)) {
      final none = part.id == 'frame_0' || part.id == 'bg_0';
      return Opacity(
        opacity: isUnlocked ? 1.0 : 0.45,
        child: part.category == 'title'
            ? const Icon(Icons.military_tech, size: 40, color: Colors.amber)
            : Container(
                decoration: BoxDecoration(
                  shape: part.category == 'frame'
                      ? BoxShape.circle
                      : BoxShape.rectangle,
                  gradient: part.category == 'background' && !none
                      ? LinearGradient(colors: [part.color1, part.color2])
                      : null,
                  border: Border.all(
                    color: none
                        ? Theme.of(context).colorScheme.outline
                        : part.color1,
                    width: part.category == 'frame' ? 5 : 1,
                  ),
                ),
              ),
      );
    }
    return Opacity(
      opacity: isUnlocked ? 1.0 : 0.45,
      child: Image.asset(
        part.assetPath,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.none,
        width: 48,
        height: 48,
        errorBuilder: (context, error, stackTrace) => Icon(
          Icons.help_outline,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}
