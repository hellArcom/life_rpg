import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/translations.dart';
import '../../models/game_models.dart';
import '../../providers/game_provider.dart';

class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  bool _searching = false;
  String _query = '';
  List<LeaderboardEntry>? _searchResults;

  Translations get t => ref.watch(translationsProvider);

  @override
  void initState() {
    super.initState();
    // Après le premier rendu : loadLeaderboard modifie l'état du provider
    // (sync + classement), interdit pendant initState/build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    await ref.read(gameProvider.notifier).loadLeaderboard();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _onRefresh() async {
    if (_query.isNotEmpty) {
      await _runSearch(_query);
    } else {
      await _load();
    }
  }

  void _onQueryChanged(String value) {
    final q = value.trim();
    setState(() {});
    _debounce?.cancel();
    if (q.isEmpty) {
      setState(() {
        _query = '';
        _searchResults = null;
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () => _runSearch(q));
  }

  Future<void> _runSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    setState(() {
      _query = q;
      _searching = true;
    });
    final results =
        await ref.read(gameProvider.notifier).searchLeaderboard(q);
    if (!mounted || _searchController.text.trim() != q) return;
    setState(() {
      _searching = false;
      _searchResults = results;
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _query = '';
      _searchResults = null;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final gameState = ref.watch(gameProvider);
    final leaderboard = gameState.leaderboard;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(t.globalLeaderboard)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: _onQueryChanged,
              onSubmitted: _runSearch,
              decoration: InputDecoration(
                hintText: t.searchPlayer,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: t.cancel,
                        onPressed: _clearSearch,
                      ),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Expanded(
            child: _query.isNotEmpty
                ? _buildSearchResults(theme, gameState)
                : _buildFullLeaderboard(leaderboard, gameState, theme),
          ),
        ],
      ),
    );
  }

  Widget _buildFullLeaderboard(List<LeaderboardEntry> leaderboard,
      GameState gameState, ThemeData theme) {
    if (_loading && leaderboard.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (leaderboard.isEmpty) {
      return _messageWithRetry(t.leaderboardOffline);
    }
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: leaderboard.length,
        itemBuilder: (context, index) {
          final entry = leaderboard[index];
          return _LeaderboardTile(
            entry: entry,
            rank: entry.rank ?? index + 1,
            isMe: entry.pseudo == gameState.user.pseudo,
          );
        },
      ),
    );
  }

  Widget _buildSearchResults(ThemeData theme, GameState gameState) {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    final results = _searchResults;
    if (results == null) {
      return _messageWithRetry(t.leaderboardOffline,
          onRetry: () => _runSearch(_query));
    }
    if (results.isEmpty) {
      return Center(
        child: Text(
          t.noPlayerFound,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: results.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                '${t.searchResults} (${results.length})',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurfaceVariant),
              ),
            );
          }
          final entry = results[index - 1];
          return _LeaderboardTile(
            entry: entry,
            rank: entry.rank ?? index,
            isMe: entry.pseudo == gameState.user.pseudo,
          );
        },
      ),
    );
  }

  Widget _messageWithRetry(String message, {VoidCallback? onRetry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry ?? _load,
              icon: const Icon(Icons.refresh),
              label: Text(t.syncNow),
            ),
          ],
        ),
      ),
    );
  }
}

class _LeaderboardTile extends ConsumerWidget {
  final LeaderboardEntry entry;
  final int rank;
  final bool isMe;

  const _LeaderboardTile({
    required this.entry,
    required this.rank,
    required this.isMe,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isMe
            ? theme.colorScheme.primary.withValues(alpha: 0.1)
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isMe
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface.withValues(alpha: 0.12)),
      ),
      child: Row(
        children: [
          _buildRankIcon(context, rank),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.pseudo,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                Text('${t.streak}: ${entry.streak} ${t.days}',
                    style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${t.level} ${entry.level}',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary)),
              Text('${entry.totalXp} ${t.xpShort}',
                  style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRankIcon(BuildContext context, int rank) {
    if (rank == 1) return const Text('🥇', style: TextStyle(fontSize: 24));
    if (rank == 2) return const Text('🥈', style: TextStyle(fontSize: 24));
    if (rank == 3) return const Text('🥉', style: TextStyle(fontSize: 24));
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12)),
      child: Text(rank.toString(),
          style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }
}
