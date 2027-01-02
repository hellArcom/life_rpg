import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/game_models.dart';

/// Humeur affichée sur le personnage, selon l'activité récente.
enum CharacterMood { neutral, happy, tired }

/// Renders the player character by compositing the selected part sprites
/// (assets/characters/`<id>.png`, laid out like a sprite sheet) in draw order,
/// with a subtle idle breathing animation.
class CharacterPreview extends StatefulWidget {
  final Map<String, String> parts;
  final double size;

  /// Rotation de teinte en degrés (0 = couleurs d'origine).
  final double hue;

  /// Petite expression ajoutée par-dessus le sprite.
  final CharacterMood mood;

  const CharacterPreview({
    super.key,
    required this.parts,
    this.size = 120,
    this.hue = 0,
    this.mood = CharacterMood.neutral,
  });

  @override
  State<CharacterPreview> createState() => _CharacterPreviewState();
}

class _CharacterPreviewState extends State<CharacterPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breathe;

  // Draw order (bottom → top), matching the brush order of the original
  // renderer: outfit (body) → face(skin) → hair → eyes → brow → mouth → hat → acc.
  static const List<String> _order = [
    'outfit', 'armor', 'skin', 'hair', 'eyes', 'brow', 'mouth', 'hat', 'acc',
    'weapon',
  ];

  @override
  void initState() {
    super.initState();
    _breathe = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _breathe.dispose();
    super.dispose();
  }

  String _part(String category) {
    final id = widget.parts[category];
    if (id != null && UserProfile.allParts.any((p) => p.id == id)) return id;
    return UserProfile.allParts
        .firstWhere((p) => p.category == category,
            orElse: () => UserProfile.allParts.first)
        .id;
  }

  @override
  Widget build(BuildContext context) {
    // Le sprite (Calques d'images) est construit une seule fois et passé en
    // `child` : seule la transformation change à chaque image de l'animation.
    Widget sprite = _StackedLayers(
      parts: widget.parts,
      size: widget.size,
      order: _order,
      partOf: _part,
    );
    if (widget.hue % 360 != 0) {
      sprite = ColorFiltered(
        colorFilter: ColorFilter.matrix(_hueMatrix(widget.hue)),
        child: sprite,
      );
    }
    if (widget.mood == CharacterMood.tired) {
      sprite = ColorFiltered(
        colorFilter: const ColorFilter.matrix(_tiredMatrix),
        child: sprite,
      );
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      // RepaintBoundary : le souffle ne redessine que le personnage, pas le
      // reste de l'écran.
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _breathe,
          child: sprite,
          builder: (context, child) {
            // Gentle up/down breathing (+ scale) so the sprite feels alive.
            final t = _breathe.value;
            final dy = -t * widget.size * 0.015;
            final scale = 1.0 + (t - 0.5) * 0.02;
            return Transform.translate(
              offset: Offset(0, dy),
              child: Transform.scale(
                scale: scale,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    child!,
                    if (widget.mood == CharacterMood.happy)
                      Positioned(
                        top: widget.size * 0.05,
                        right: widget.size * 0.04,
                        child: Opacity(
                          opacity: 0.4 + 0.6 * t,
                          child: Icon(
                            Icons.auto_awesome,
                            size: widget.size * 0.16,
                            color: Colors.amber,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Rotation de teinte standard appliquée aux pixels du sprite.
List<double> _hueMatrix(double degrees) {
  final rad = degrees * math.pi / 180;
  final c = math.cos(rad);
  final s = math.sin(rad);
  return [
    0.213 + c * 0.787 - s * 0.213,
    0.715 - c * 0.715 - s * 0.715,
    0.072 - c * 0.072 + s * 0.928,
    0, 0,
    0.213 - c * 0.213 + s * 0.143,
    0.715 + c * 0.285 + s * 0.140,
    0.072 - c * 0.072 - s * 0.283,
    0, 0,
    0.213 - c * 0.213 - s * 0.787,
    0.715 - c * 0.715 + s * 0.715,
    0.072 + c * 0.928 + s * 0.072,
    0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// Légère désaturation quand le joueur est fatigué.
const List<double> _tiredMatrix = [
  0.60, 0.30, 0.10, 0, 0,
  0.30, 0.60, 0.10, 0, 0,
  0.30, 0.30, 0.50, 0, 0,
  0, 0, 0, 1, 0,
];

class _StackedLayers extends StatelessWidget {
  final Map<String, String> parts;
  final double size;
  final List<String> order;
  final String Function(String) partOf;

  const _StackedLayers({
    required this.parts,
    required this.size,
    required this.order,
    required this.partOf,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: order.map((cat) {
        final id = partOf(cat);
        final asset = 'assets/characters/$id.png';
        return Positioned.fill(
          child: IgnorePointer(
            child: Image.asset(
              asset,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.none,
              errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
            ),
          ),
        );
      }).toList(),
    );
  }
}
