import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/translations.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/character_preview.dart';

/// Carte de progression partageable : un visuel soigné (capturé en PNG) et
/// un résumé texte, à envoyer sur les réseaux sociaux ou à des amis.
class ShareProgressScreen extends ConsumerStatefulWidget {
  const ShareProgressScreen({super.key});

  @override
  ConsumerState<ShareProgressScreen> createState() =>
      _ShareProgressScreenState();
}

class _ShareProgressScreenState extends ConsumerState<ShareProgressScreen> {
  final GlobalKey _cardKey = GlobalKey();
  bool _sharing = false;

  String _summaryText(Translations t, UserProfile user) => t.notif(
        'shareSummary',
        {
          'level': user.level,
          'xp': user.globalXp,
          'streak': user.streak,
        },
      );

  Future<void> _copySummary() async {
    final t = ref.read(translationsProvider);
    final user = ref.read(gameProvider).user;
    await Clipboard.setData(ClipboardData(text: _summaryText(t, user)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.shareCopied)),
    );
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final t = ref.read(translationsProvider);
    final user = ref.read(gameProvider).user;
    final text = _summaryText(t, user);
    final subject = t.shareProgressSubject;
    try {
      if (!kIsWeb) {
        final boundary = _cardKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
        if (boundary != null) {
          final image = await boundary.toImage(pixelRatio: 3.0);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          if (data != null) {
            final dir = await getTemporaryDirectory();
            final file = io.File('${dir.path}/life_rpg_progression.png');
            await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
            await Share.shareXFiles(
              [XFile(file.path)],
              text: text,
              subject: subject,
            );
            return;
          }
        }
      }
      // Web ou capture impossible : on partage le résumé texte.
      await Share.share(text, subject: subject);
    } catch (e) {
      debugPrint('share progress: $e');
      try {
        await Share.share(text, subject: subject);
      } catch (e2) {
        debugPrint('share progress fallback: $e2');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(t.error)),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);
    final gameState = ref.watch(gameProvider);
    final user = gameState.user;
    final settings = ref.watch(settingsProvider);
    final completedQuests = gameState.quests
        .where((q) => q.status == QuestStatus.completed)
        .length;

    return Scaffold(
      appBar: AppBar(title: Text(t.shareProgressTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: RepaintBoundary(
                key: _cardKey,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.noScaling,
                  ),
                  child: _ProgressCard(
                    user: user,
                    tagline: t.translateUserTitle(user.currentTitle),
                    hue: settings.characterHue,
                    completedQuests: completedQuests,
                    t: t,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 50),
            ),
            onPressed: _sharing ? null : _share,
            icon: _sharing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share),
            label: Text(t.share),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
            ),
            onPressed: _copySummary,
            icon: const Icon(Icons.copy, size: 18),
            label: Text(t.copySummary),
          ),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  final UserProfile user;
  final String tagline;
  final double hue;
  final int completedQuests;
  final Translations t;

  const _ProgressCard({
    required this.user,
    required this.tagline,
    required this.hue,
    required this.completedQuests,
    required this.t,
  });

  @override
  Widget build(BuildContext context) {
    final xpStart = xpForLevel(user.level);
    final xpGoal = xpForLevel(user.level + 1);
    final progress = xpGoal > xpStart
        ? ((user.globalXp - xpStart) / (xpGoal - xpStart)).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A1040), Color(0xFF0B1530), Color(0xFF102A43)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFFFC857).withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Marque + niveau
          Row(
            children: [
              const Text(
                '⚔️ LIFE RPG',
                style: TextStyle(
                  color: Color(0xFFFFC857),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  fontSize: 15,
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFC857),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${t.levelPrefix} ${user.level}',
                  style: const TextStyle(
                    color: Color(0xFF1A1040),
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Avatar
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  const Color(0xFF7C4DFF).withValues(alpha: 0.55),
                  const Color(0xFF7C4DFF).withValues(alpha: 0.08),
                  Colors.transparent,
                ],
              ),
            ),
            alignment: Alignment.center,
            child: CharacterPreview(
              parts: user.characterParts,
              size: 96,
              hue: hue,
              mood: user.comboDays > 0
                  ? CharacterMood.happy
                  : CharacterMood.neutral,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            user.pseudo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            tagline.toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFFFC857),
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 14),
          // Barre d'XP
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                t.totalXp,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              Text(
                '${user.globalXp} ${t.xpShort}',
                style: const TextStyle(
                    color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 10,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor:
                  const AlwaysStoppedAnimation<Color>(Color(0xFF4DD0E1)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  emoji: '🔥',
                  value: '${user.streak} ${t.dayShort}',
                  label: t.streak,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  emoji: '⚡',
                  value: '${user.comboDays} ${t.dayShort}',
                  label: t.dailyCombo,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  emoji: '✅',
                  value: '$completedQuests',
                  label: t.questsCompletedLabel,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  emoji: '🪙',
                  value: '${user.coins}',
                  label: t.coinsLabel,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('🏅 ', style: TextStyle(fontSize: 14)),
              Text(
                '${user.badgeIds.length} ${t.badges}',
                style: const TextStyle(
                    color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Life RPG · liferpg.dpdns.org',
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String emoji;
  final String value;
  final String label;

  const _StatTile({
    required this.emoji,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 10),
          ),
        ],
      ),
    );
  }
}
