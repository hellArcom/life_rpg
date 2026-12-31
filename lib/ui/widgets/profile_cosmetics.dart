import 'package:flutter/material.dart';
import '../../core/translations.dart';
import '../../models/game_models.dart';
import 'character_preview.dart';

CharacterPartDefinition? _equipped(
    Map<String, String> parts, String category, String none) {
  final id = parts[category];
  if (id == null || id == none) return null;
  return UserProfile.allParts
      .where((p) => p.id == id && p.category == category)
      .firstOrNull;
}

/// Dégradé du fond de profil équipé, ou null pour le fond par défaut.
/// Les fonds sont sombres : le texte posé dessus doit être clair.
LinearGradient? profileBackground(Map<String, String> parts) {
  final def = _equipped(parts, 'background', 'bg_0');
  if (def == null) return null;
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [def.color1, def.color2],
  );
}

/// Titre affiché, traduit : celui choisi par le joueur ou celui du niveau.
String profileTitleText(Translations t, UserProfile user,
    [Map<String, String>? parts]) {
  final title = parts == null
      ? user.equippedTitle
      : _equipped(parts, 'title', 'title_0');
  return title == null
      ? t.translateUserTitle(user.currentTitle)
      : t.get('part_${title.id}');
}

/// Avatar dans son halo, entouré du cadre équipé.
class ProfileAvatar extends StatelessWidget {
  final Map<String, String> parts;
  final double size;
  final double hue;
  final CharacterMood mood;
  final Color glow;

  const ProfileAvatar({
    super.key,
    required this.parts,
    required this.size,
    required this.glow,
    this.hue = 0,
    this.mood = CharacterMood.neutral,
  });

  @override
  Widget build(BuildContext context) {
    final frame = _equipped(parts, 'frame', 'frame_0');
    Widget avatar = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            glow.withValues(alpha: 0.45),
            glow.withValues(alpha: 0.1),
            Colors.transparent,
          ],
        ),
        border: frame == null
            ? null
            : Border.all(color: frame.color1, width: 4),
      ),
      alignment: Alignment.center,
      child: CharacterPreview(parts: parts, size: size, hue: hue, mood: mood),
    );
    if (frame != null) {
      avatar = Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: frame.color2, width: 3),
        ),
        child: avatar,
      );
    }
    return SizedBox(width: size + 24, height: size + 24, child: avatar);
  }
}
