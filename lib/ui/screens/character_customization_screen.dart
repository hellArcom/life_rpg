import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../../core/translations.dart';
import '../widgets/character_preview.dart';

class CharacterCustomizationScreen extends ConsumerStatefulWidget {
  const CharacterCustomizationScreen({super.key});

  @override
  ConsumerState<CharacterCustomizationScreen> createState() =>
      _CharacterCustomizationScreenState();
}

class _CharacterCustomizationScreenState
    extends ConsumerState<CharacterCustomizationScreen> {
  static const _categoryTabs = ['skin', 'hair', 'eyes', 'brow', 'mouth', 'outfit', 'hat', 'acc'];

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
            const SizedBox(height: 24),
            CharacterPreview(
              parts: previewParts,
              size: 140,
              hue: settings.characterHue,
              mood: user.comboDays > 0
                  ? CharacterMood.happy
                  : CharacterMood.neutral,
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
                children: [
                  const Icon(Icons.palette, size: 18),
                  const SizedBox(width: 8),
                  Text(t.characterColor, style: const TextStyle(fontSize: 12)),
                  Expanded(
                    child: Slider(
                      value: settings.characterHue,
                      min: 0,
                      max: 360,
                      onChanged: settingsNotifier.setCharacterHue,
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
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.85,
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
                                      style: TextStyle(
                                        fontSize: 11,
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
                                          style: const TextStyle(fontSize: 11, color: Colors.amber),
                                        ),
                                      )
                                    else if (isPreviewed)
                                      Text(
                                        t.previewLocked,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 11, color: Colors.tealAccent),
                                      )
                                    else if (isUnlocked)
                                      Text(
                                        t.equip,
                                        style: const TextStyle(fontSize: 11, color: Colors.cyan),
                                      )
                                    else if (part.cost > 0)
                                      Text(
                                        '${part.cost} 🪙',
                                        style: const TextStyle(fontSize: 11, color: Colors.amber),
                                      )
                                    else
                                      Text(
                                        '${t.levelRequired} ${part.unlockLevel}',
                                        style: TextStyle(
                                            fontSize: 11,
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
      default: return cat;
    }
  }

  Widget _partIcon(BuildContext context, CharacterPartDefinition part, bool isUnlocked) {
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
