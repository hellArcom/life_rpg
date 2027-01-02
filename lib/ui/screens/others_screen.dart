import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../providers/game_provider.dart';
import '../../core/data_export.dart';
import '../../core/translations.dart';
import 'settings_screen.dart';
import 'referral_screen.dart';
import 'account_link_screen.dart';
import 'leaderboard_screen.dart';
import 'gdpr_screen.dart';
import 'ai_screen.dart';
import 'bets_screen.dart';
import 'guilds_screen.dart';


import 'dart:io' as io;

class OthersScreen extends ConsumerStatefulWidget {
  const OthersScreen({super.key});

  @override
  ConsumerState<OthersScreen> createState() => _OthersScreenState();
}

class _OthersScreenState extends ConsumerState<OthersScreen> {
  /// Vrai pendant un export ou un import : on montre un indicateur.
  bool _busy = false;

  Future<void> _exportData() async {
    final t = ref.read(translationsProvider);
    final game = ref.read(gameProvider.notifier);
    final data = game.exportData();

    final fileName = datedFileName('life_rpg_backup');
    setState(() => _busy = true);
    try {
      final path = await saveJsonToDocuments(data, fileName);
      if (!mounted) return;
      // `null` : l'utilisateur a annulé, on ne dit rien.
      if (path == null) return;
      // Le chemin rendu par Android n'est pas fiable : on donne le nom.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.savedFile(fileName))),
      );
    } catch (e) {
      debugPrint('Export error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.exportError)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importData() async {
    final t = ref.read(translationsProvider);
    final result = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['json']);
        
    if (result != null) {
      setState(() => _busy = true);
      try {
        String content;
        if (kIsWeb) {
          content = utf8.decode(result.files.single.bytes!);
        } else {
          final file = io.File(result.files.single.path!);
          content = await file.readAsString();
        }

        // L'import remplace tout : on demande l'accord, un mauvais fichier
        // ferait perdre les données sans retour possible.
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            scrollable: true,
            title: Text(t.importConfirmTitle),
            content: Text(t.importConfirmBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(t.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(t.importConfirmAction,
                    style: const TextStyle(color: Colors.red)),
              ),
            ],
          ),
        );
        if (confirmed != true) return;

        ref.read(gameProvider.notifier).importData(content);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(t.dataImported)));
        }
      } catch (e) {
        debugPrint('Import error: $e');
        if (mounted) {
          final details = e is FormatException ? e.message : t.importError;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('${t.importError}: $details')));
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(t.others.toUpperCase())),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(),
            ),
          _buildFeatureCard(
            context,
            t.bets.toUpperCase(),
            t.inProgress,
            Icons.casino,
            Colors.amber,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const BetsScreen())),
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            t.guilds.toUpperCase(),
            t.joinOrCreateGuild,
            Icons.shield,
            Colors.green,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const GuildsScreen())),
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            t.focusMode,
            t.focusModeDesc,
            Icons.timer_off,
            Colors.cyan,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const FocusModeScreen())),
          ),
          const SizedBox(height: 16),
          // Export, import et gestion RGPD au même endroit.
          _buildFeatureCard(
            context,
            t.dataAndPrivacy,
            t.dataAndPrivacyDesc,
            Icons.import_export,
            Colors.amber,
            () => _showDataDialog(context, t),
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            t.referral,
            t.referralDesc,
            Icons.group_add,
            Colors.pink,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const ReferralScreen())),
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            t.globalLeaderboard,
            t.globalRankingDesc,
            Icons.leaderboard,
            Colors.deepPurple,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const LeaderboardScreen())),
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            t.accountSync,
            t.linkAccountHint,
            Icons.cloud_sync,
            Colors.blue,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const AccountLinkScreen())),
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            t.donate,
            t.donateDesc,
            Icons.favorite,
            Colors.red,
            () async {
              final uri = Uri.parse('https://ko-fi.com/arcom');
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            '${t.aiAssistant} · ${t.aiBeta}',
            t.aiAssistantDesc,
            Icons.auto_awesome,
            Colors.teal,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const AiScreen())),
          ),
          const SizedBox(height: 16),
          _buildFeatureCard(
            context,
            t.settings,
            t.settingsDesc,
            Icons.settings,
            Colors.grey,
            () => Navigator.push(context,
                MaterialPageRoute(builder: (context) => const SettingsScreen())),
          ),
        ],
      ),
    );
  }

  void _showDataDialog(BuildContext context, Translations t) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(t.dataAndPrivacy),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
                leading: const Icon(Icons.upload),
                title: Text(t.export),
                onTap: () {
                  Navigator.pop(context);
                  _exportData();
                }),
            ListTile(
                leading: const Icon(Icons.download),
                title: Text(t.import),
                onTap: () {
                  Navigator.pop(context);
                  _importData();
                }),
            ListTile(
                leading: const Icon(Icons.shield),
                title: Text(t.gdpr),
                subtitle: Text(t.gdprDesc, style: const TextStyle(fontSize: 12)),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const GdprScreen()));
                }),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureCard(BuildContext context, String title, String desc,
      IconData icon, Color color, VoidCallback? onTap) {
    return Card(
      child: ListTile(
        onTap: onTap,
        enabled: onTap != null,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.2),
          child: Icon(icon, color: color),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(desc, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

class FocusModeScreen extends ConsumerStatefulWidget {
  const FocusModeScreen({super.key});

  @override
  ConsumerState<FocusModeScreen> createState() => _FocusModeScreenState();
}

class _FocusModeScreenState extends ConsumerState<FocusModeScreen>
    with WidgetsBindingObserver {
  Translations get t => ref.watch(translationsProvider);
  int _selectedMinutes = 5;
  int _remainingSeconds = 0;
  Timer? _timer;
  bool _isActive = false;
  bool _hasFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isActive && state != AppLifecycleState.resumed) {
      _failSession();
    }
  }

  void _startSession() {
    _timer?.cancel();
    setState(() {
      _remainingSeconds = _selectedMinutes * 60;
      _isActive = true;
      _hasFailed = false;
    });

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds > 0) {
        setState(() => _remainingSeconds--);
      } else {
        _completeSession();
      }
    });
  }

  void _completeSession() {
    _timer?.cancel();
    final mins = _selectedMinutes;
    ref.read(gameProvider.notifier).addFocusXp(mins);

    setState(() {
      _isActive = false;
    });

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(t.successTitle),
        content: Text(
            '${t.focusSuccess1} ${t.focusSuccess2} ${mins * 5} ${t.focusSuccess3}'),
        actions: [
          ElevatedButton(
              onPressed: () => Navigator.pop(context), child: Text(t.superExcl)),
        ],
      ),
    );
  }

  void _failSession() {
    if (!_isActive) return;
    _timer?.cancel();
    setState(() {
      _isActive = false;
      _hasFailed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.cyan.withValues(alpha: 0.1),
              Colors.black,
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!_isActive) ...[
                      const Icon(Icons.self_improvement,
                          size: 80, color: Colors.cyan),
                      const SizedBox(height: 24),
                      Text(t.focusModeTitle,
                          style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: Colors.white)),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 40, vertical: 16),
                        child: Text(
                          t.focusLeaveWarning,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey),
                        ),
                      ),
                      const SizedBox(height: 40),
                      Wrap(
                        spacing: 12,
                        children: [5, 10, 20, 30, 60]
                            .map((m) => ChoiceChip(
                                  label: Text('$m ${t.minShort}'),
                                  selected: _selectedMinutes == m,
                                  onSelected: (val) =>
                                      setState(() => _selectedMinutes = m),
                                ))
                            .toList(),
                      ),
                      const SizedBox(height: 40),
                      if (_hasFailed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: Text(t.focusFail,
                              style: TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.cyan,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 40, vertical: 15),
                        ),
                        onPressed: _startSession,
                        child: Text(t.start,
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(t.back,
                              style: TextStyle(color: Colors.white54))),
                    ] else ...[
                      Text(t.stayFocused,
                          style: TextStyle(
                              letterSpacing: 4,
                              color: Colors.cyan,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 40),
                      Text(
                        '${(_remainingSeconds ~/ 60).toString().padLeft(2, '0')}:${(_remainingSeconds % 60).toString().padLeft(2, '0')}',
                        style: const TextStyle(
                            fontSize: 100,
                            fontWeight: FontWeight.w100,
                            color: Colors.white,
                            fontFamily: 'monospace'),
                      ),
                      const SizedBox(height: 40),
                      const CircularProgressIndicator(
                          color: Colors.cyan, strokeWidth: 2),
                      const SizedBox(height: 80),
                      Text(t.dontLeaveApp,
                          style: TextStyle(
                              color: Colors.white24,
                              fontStyle: FontStyle.italic)),
                      const SizedBox(height: 20),
                      TextButton(
                        onPressed: () {
                          _failSession();
                        },
                        child: Text(t.abandon,
                            style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
