import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/translations.dart';
import '../../providers/game_provider.dart';

class XPBar extends ConsumerWidget {
  final int currentXp;
  final int level;
  final String label;

  const XPBar({
    super.key,
    required this.currentXp,
    required this.level,
    required this.label,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final xpForCurrentLevel = xpForLevel(level);
    final xpForNextLevel = xpForLevel(level + 1);
    final xpInRange = currentXp - xpForCurrentLevel;
    final totalInRange = xpForNextLevel - xpForCurrentLevel;
    final progress = (xpInRange / totalInRange).clamp(0.0, 1.0);
    // XP manquant pour le niveau suivant.
    final remaining = (xpForNextLevel - currentXp).clamp(0, xpForNextLevel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            // Flexible : avec une police plus large (OpenDyslexic), la valeur
            // peut passer sur deux lignes au lieu de déborder à droite.
            Flexible(
              child: Text(
                '$currentXp / $xpForNextLevel ${t.xpShort}',
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 12,
            backgroundColor:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12),
            valueColor: AlwaysStoppedAnimation<Color>(Theme.of(context).colorScheme.primary),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          t.xpLeft(remaining),
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
