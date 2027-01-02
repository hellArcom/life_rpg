import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';
import '../../providers/settings_provider.dart';
import '../../core/translations.dart';
import '../../core/utils.dart';
import '../widgets/xp_bar.dart';
import '../widgets/celebration_overlay.dart';
import '../widgets/character_preview.dart';
import '../widgets/profile_cosmetics.dart';
import 'character_customization_screen.dart';
import 'streak_milestones_screen.dart';
import 'evening_history_screen.dart';
import 'share_progress_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _celebrationShown = false;

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);
    final settings = ref.watch(settingsProvider);
    final user = ref.watch(gameProvider.select((s) => s.user));
    final celebrationPending = ref.watch(gameProvider.select((s) => s.celebrationPending));
    final allBadges = ref.watch(gameProvider.select((s) => s.availableBadges));
    final quests = ref.watch(gameProvider.select((s) => s.quests));
    final eveningLog = ref.watch(gameProvider.select((s) => s.eveningLog));
    final weeklyChestProgress =
        ref.watch(gameProvider.select((s) => s.weeklyChestProgress));
    final weeklyChestClaimed =
        ref.watch(gameProvider.select((s) => s.weeklyChestClaimed));
    final dayEndHour = settings.dayEndHour;
    final background = profileBackground(user.characterParts);
    final completedToday = quests
        .where((q) =>
            q.status == QuestStatus.completed &&
            isSameDay(q.lastCompletedDate, DateTime.now(),
                dayEndHour: dayEndHour))
        .length;
    final unlockedBadges = allBadges.where((GameBadge b) => user.badgeIds.contains(b.id)).toList();
    final notifier = ref.read(gameProvider.notifier);
    final gameState = GameState(
      user: user,
      skills: ref.read(gameProvider).skills,
      quests: quests,
      rewards: ref.read(gameProvider).rewards,
      categories: ref.read(gameProvider).categories,
      bets: ref.read(gameProvider).bets,
      availableBadges: allBadges,
      availableGuilds: ref.read(gameProvider).availableGuilds,
      currentGuild: ref.read(gameProvider).currentGuild,
      guildMessages: ref.read(gameProvider).guildMessages,
      leaderboard: ref.read(gameProvider).leaderboard,
      shopItems: ref.read(gameProvider).shopItems,
      lootBoxes: ref.read(gameProvider).lootBoxes,
      lootBoxProgress: ref.read(gameProvider).lootBoxProgress,
      weeklyXpLog: ref.read(gameProvider).weeklyXpLog,
      lastWeeklyLogWeekStart: ref.read(gameProvider).lastWeeklyLogWeekStart,
      lastPenaltyDate: ref.read(gameProvider).lastPenaltyDate,
      celebrationPending: celebrationPending,
      eveningLog: eveningLog,
    );

    if (celebrationPending && !_celebrationShown) {
      _celebrationShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => CelebrationOverlay(
            title: t.questComplete,
            subtitle: '+ ${t.coinsLabel} !',
            onDismiss: () {
              ref.read(gameProvider.notifier).dismissCelebration();
              Navigator.of(context).pop();
            },
          ),
        );
        // Autorise la célébration de la quête suivante dans la même session.
        if (mounted) setState(() => _celebrationShown = false);
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(t.heroProfile),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: t.shareProgress,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ShareProgressScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: t.changePseudo,
            onPressed: () => _showEditPseudoDialog(context, ref, user.pseudo, t),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(background == null ? 0 : 16),
              decoration: BoxDecoration(
                gradient: background,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                children: [
                  // Section Avatar & Skin Évolutif
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      ProfileAvatar(
                        parts: user.characterParts,
                        size: 100,
                        glow: Theme.of(context).colorScheme.primary,
                        hue: settings.characterHue,
                        mood: user.comboDays > 0
                            ? CharacterMood.happy
                            : CharacterMood.neutral,
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: Semantics(
                          button: true,
                          label: t.customize,
                          child: Tooltip(
                            message: t.customize,
                            child: GestureDetector(
                              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CharacterCustomizationScreen())),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.edit, size: 16, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    user.pseudo,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: background == null
                          ? Theme.of(context).colorScheme.primary
                          : Colors.white,
                    ),
                  ),
                  Text(
                    profileTitleText(t, user).toUpperCase(),
                    style: const TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 2),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${t.levelPrefix} ${user.level}',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: background == null ? null : Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            XPBar(currentXp: user.globalXp, level: user.level, label: t.progressionNextLevel),
            const SizedBox(height: 24),

            // Objectifs proches & combo quotidien
            _buildNearGoals(context, user, gameState, t),
            const SizedBox(height: 12),
            _buildComboCard(context, user, completedToday, t),
            const SizedBox(height: 24),

            // Une seule carte pour les quatre actions : moins de défilement.
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.1)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildActionCard(
                          context, '🎁', t.dailyReward,
                          user.lastDailyRewardDate != null &&
                                  isSameDay(user.lastDailyRewardDate!, DateTime.now(),
                                      dayEndHour: dayEndHour)
                              ? '${t.dayLabel} ${user.dailyRewardDay} ✓' : '${t.dayLabel} ${(user.dailyRewardDay % 7) + 1}',
                          () => notifier.claimDailyReward(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildActionCard(
                          context, '🧊', t.streakFreezeLabel,
                          user.streakFreezeDaysLeft > 0 ? '${user.streakFreezeDaysLeft} ${t.days} ⛵' : '-50💰',
                          () => _confirmStreakFreeze(context, t, notifier),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildActionCard(
                          context, '🏆', t.milestones,
                          user.streak > 0 ? '${user.streak} / ${UserProfile.streakMilestones.firstWhere((m) => m > user.streak, orElse: () => user.streak)} ${t.days}' : t.start,
                          () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StreakMilestonesScreen())),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildActionCard(
                          context, '🌙', t.eveningEntryTitle,
                          notifier.canSubmitEveningEntry() ? '+10💰' : '✓ ${t.eveningDone}',
                          () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const EveningHistoryScreen()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Stats : les pièces sont déjà dans la barre du haut.
            Row(
              children: [
                Expanded(child: _buildStatCard(context, t.streak, '${user.streak} ${t.days}', Icons.fireplace, Colors.orange)),
                const SizedBox(width: 12),
                Expanded(child: _buildStatCard(context, t.multiplier, 'x${user.effectiveXpMultiplier.toStringAsFixed(1)}', Icons.trending_up, Colors.cyan)),
                const SizedBox(width: 12),
                Expanded(child: _buildStatCard(context, t.quests,
                    '${gameState.quests.where((q) => q.status == QuestStatus.completed).length}',
                    Icons.check_circle, Colors.green)),
              ],
            ),
            const SizedBox(height: 24),

            // Coffre hebdomadaire
            _buildWeeklyChestCard(context, weeklyChestProgress, weeklyChestClaimed, t),
            const SizedBox(height: 24),

            // Loot box progress
            if (gameState.lootBoxes.isNotEmpty)
              _buildLootBoxProgress(context, gameState, t),
            const SizedBox(height: 24),

            _buildBadgesSection(context, unlockedBadges, t, user),
          ],
        ),
      ),
    );
  }

  Widget _buildActionCard(BuildContext context, String emoji, String title, String subtitle, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1)),
        ),
        child: Column(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(height: 4),
                          Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
            Text(subtitle, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Widget _buildNearGoals(
      BuildContext context, UserProfile user, GameState gameState, Translations t) {
    final xpStart = xpForLevel(user.level).toDouble();
    final xpGoal = xpForLevel(user.level + 1).toDouble();
    final xpProgress = xpGoal > xpStart
        ? ((user.globalXp - xpStart) / (xpGoal - xpStart)).clamp(0.0, 1.0)
        : 0.0;
    // XP manquant pour le prochain niveau.
    final xpRemaining = (xpGoal.toInt() - user.globalXp).clamp(0, xpGoal.toInt());
    final openBoxes = gameState.lootBoxes
        .where((b) => gameState.lootBoxProgress < b.questsRequired)
        .toList()
      ..sort((a, b) => a.questsRequired.compareTo(b.questsRequired));
    final nextBox = openBoxes.isEmpty ? null : openBoxes.first;
    final rows = <Widget>[
      _buildGoalRow(
        context,
        icon: Icons.auto_awesome,
        title: t.xpToNextLevel,
        value:
            '${user.globalXp} / ${xpGoal.toInt()} XP · ${t.xpLeft(xpRemaining)}',
        progress: xpProgress,
        color: Theme.of(context).colorScheme.primary,
      ),
      if (nextBox != null)
        _buildGoalRow(
          context,
          emoji: nextBox.icon,
          title: '${t.lootBox} : ${t.translateLootBox(nextBox.id)}',
          value:
              '${gameState.lootBoxProgress} / ${nextBox.questsRequired} ${t.quests}',
          progress: nextBox.questsRequired == 0
              ? 1.0
              : (gameState.lootBoxProgress / nextBox.questsRequired)
                  .clamp(0.0, 1.0),
          color: Colors.amber,
        ),
      // Les jalons de série ont leur propre carte plus bas : pas de doublon.
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('🎯 ${t.nearGoals}',
              style: const TextStyle(
                  fontWeight: FontWeight.bold, letterSpacing: 1.1)),
          const SizedBox(height: 12),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _buildGoalRow(
    BuildContext context, {
    IconData? icon,
    String? emoji,
    required String title,
    required String value,
    required double progress,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (emoji != null)
              Text(emoji, style: const TextStyle(fontSize: 16))
            else
              Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            // Titre et valeur l'un sous l'autre : la valeur ne déborde plus
            // à droite avec une police large ou un grand texte.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(value,
                      style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            backgroundColor:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12),
            color: color,
            minHeight: 6,
          ),
        ),
      ],
    );
  }

  Widget _buildComboCard(BuildContext context, UserProfile user,
      int completedToday, Translations t) {
    const target = GameNotifier.comboDailyTarget;
    final progress = (completedToday / target).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.orange.withValues(alpha: 0.15),
            Colors.red.withValues(alpha: 0.06),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🔥', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(t.dailyCombo,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              Text('${user.comboDays} ${t.days}',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: Colors.orange)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor:
                  Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12),
              color: Colors.orange,
              minHeight: 8,
            ),
          ),
          const SizedBox(height: 6),
          Text('$completedToday / $target · ${t.comboHint}',
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildWeeklyChestCard(BuildContext context, int progress,
      bool claimed, Translations t) {
    const target = GameNotifier.weeklyChestTarget;
    final ready = !claimed && progress >= target;
    return GestureDetector(
      onTap: ready ? () => _openWeeklyChestDialog(context, t) : null,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: ready
              ? Colors.green.withValues(alpha: 0.12)
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: ready
                ? Colors.green.withValues(alpha: 0.4)
                : Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.1),
          ),
        ),
        child: Column(
          children: [
            Row(
              children: [
                const Text('🗝️', style: TextStyle(fontSize: 24)),
                const SizedBox(width: 8),
                // Titre et état l'un sous l'autre : le texte « Coffre ouvert
                // cette semaine ✓ » débordait à droite avec OpenDyslexic, et
                // peut maintenant passer sur deux lignes sur petit écran.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.weeklyChest,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (!ready)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            claimed ? t.weeklyChestDone : '$progress / $target',
                            style: TextStyle(
                                fontSize: 11,
                                color: claimed
                                    ? Colors.green
                                    : Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
                if (ready)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.green,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(t.open,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: claimed ? 1.0 : (progress / target).clamp(0.0, 1.0),
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.12),
                color: claimed ? Colors.green : Colors.amber,
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 6),
            Text(t.weeklyChestHint,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  void _openWeeklyChestDialog(BuildContext context, Translations t) {
    final notifier = ref.read(gameProvider.notifier);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => CelebrationOverlay(
        title: '🗝️ ${t.weeklyChest}',
        subtitle: t.opening,
        onDismiss: () {
          final msg = notifier.openWeeklyChest();
          Navigator.of(context).pop();
          if (msg != null && context.mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              showDialog(
                context: context,
                builder: (_) => AlertDialog(
                  scrollable: true,
                  title: Text('${t.weeklyChest} · ${t.reward}'),
                  content: Text(msg,
                      style: const TextStyle(fontSize: 18, height: 1.5)),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(t.superExcl),
                    ),
                  ],
                ),
              );
            });
          }
        },
      ),
    );
  }

  Widget _buildLootBoxProgress(BuildContext context, GameState gameState, Translations t) {
    if (gameState.lootBoxes.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final box in gameState.lootBoxes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _buildLootBoxTile(context, gameState, box, t),
          ),
      ],
    );
  }

  Widget _buildLootBoxTile(
      BuildContext context, GameState gameState, LootBox box, Translations t) {
    final ready = gameState.lootBoxProgress >= box.questsRequired;
    final progress = box.questsRequired == 0
        ? 1.0
        : (gameState.lootBoxProgress / box.questsRequired).clamp(0.0, 1.0);
    return GestureDetector(
      onTap: ready ? () => _openLootBoxDialog(context, box, t) : null,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: ready ? Colors.green.withValues(alpha: 0.1) : Colors.amber.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ready ? Colors.green.withValues(alpha: 0.3) : Colors.amber.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Text(box.icon, style: const TextStyle(fontSize: 24)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${t.lootBox} : ${t.translateLootBox(box.id)}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 8),
                if (ready)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.green,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(t.open, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                  )
                else
                  Text('${gameState.lootBoxProgress}/${box.questsRequired}', style: const TextStyle(color: Colors.amber)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: ready ? 1.0 : progress,
                backgroundColor:
                    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12),
                color: ready ? Colors.green : Colors.amber,
                minHeight: 8,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openLootBoxDialog(BuildContext context, LootBox box, Translations t) {
    final notifier = ref.read(gameProvider.notifier);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => CelebrationOverlay(
        title: '${box.icon} ${t.translateLootBox(box.id)}',
        subtitle: t.opening,
        onDismiss: () {
          final result = notifier.openLootBox(boxId: box.id);
          Navigator.of(context).pop();
          if (result != null && context.mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) _showLootBoxReward(context, box, result, t);
            });
          }
        },
      ),
    );
  }

  void _showLootBoxReward(
      BuildContext context, LootBox box, String msg, Translations t) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        title: Text('${box.icon} ${t.reward}'),
        content: Text(msg, style: const TextStyle(fontSize: 18, height: 1.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t.superExcl),
          ),
        ],
      ),
    );
  }

  void _confirmStreakFreeze(BuildContext context, Translations t, GameNotifier notifier) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        title: Text(t.streakFreezeTitle),
        content: Text(t.streakFreezeMsg),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t.cancel),
          ),
          TextButton(
            onPressed: () {
              notifier.activateStreakFreeze();
              Navigator.of(context).pop();
            },
            child: Text(t.confirm),
          ),
        ],
      ),
    );
  }

  void _showEditPseudoDialog(BuildContext context, WidgetRef ref, String currentPseudo, Translations t) {
    String newPseudo = currentPseudo;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(t.changePseudo),
        content: TextFormField(
          initialValue: currentPseudo,
          decoration: InputDecoration(labelText: t.newPseudo),
          onChanged: (v) => newPseudo = v,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
          ElevatedButton(
            onPressed: () {
              final trimmed = newPseudo.trim();
              if (trimmed.isNotEmpty) {
                ref.read(gameProvider.notifier).updatePseudo(trimmed);
                Navigator.pop(context);
              }
            },
            child: Text(t.save),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(BuildContext context, String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 8),
          Text(title, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildBadgesSection(BuildContext context, List<GameBadge> unlockedBadges, Translations t, UserProfile user) {
    // Hauteur des cases calculée d'après le texte réel : une grille à ratio
    // fixe débordait avec la police OpenDyslexic quand un titre passait sur
    // deux lignes.
    final textScaler = MediaQuery.textScalerOf(context);
    final badgeHeight = 16 +
        2 * textScaler.scale(12) * 1.4 +
        2 * textScaler.scale(11) * 1.4 +
        8;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t.myExpertBadges, style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2)),
        const SizedBox(height: 16),
        if (unlockedBadges.isEmpty)
          Center(child: Text(t.noBadges, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12))),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: badgeHeight,
          ),
          itemCount: unlockedBadges.length,
          itemBuilder: (context, index) {
            final badge = unlockedBadges[index];
            return Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.amber.withValues(alpha: 0.2), Colors.transparent],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Text(badge.icon, style: const TextStyle(fontSize: 28)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.translateBadgeTitle(badge.id),
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                        Text(t.translateBadgeDesc(badge.id), style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant), maxLines: 2, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
