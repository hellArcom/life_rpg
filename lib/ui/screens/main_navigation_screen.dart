import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../widgets/add_quest_dialog.dart';
import '../../models/game_models.dart';
import '../../core/tab_request.dart';
import '../../core/translations.dart';
import '../../providers/game_provider.dart';
import '../../services/update_service.dart';
import '../../services/notification_service.dart';
import '../../core/offline_manager.dart';
import '../../providers/settings_provider.dart';
import 'home_screen.dart';
import 'quests_screen.dart';
import 'calendar_screen.dart';
import 'skills_screen.dart';
import 'others_screen.dart';
import 'shop_screen.dart';
import 'weekly_summary_screen.dart';

class MainNavigationScreen extends ConsumerStatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  ConsumerState<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen>
    with WidgetsBindingObserver {
  static const platform = MethodChannel('com.arcom.life_rpg/widget');
  int _currentIndex = 0;
  Timer? _dailyTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    mainTabRequest.addListener(_onTabRequest);
    _setupWidgetListener();
    _checkInitialAction();
    _onAppReady();
    // L'app peut rester ouverte plusieurs jours : on refait les contrôles
    // périodiques au lieu de les faire une seule fois au démarrage.
    _dailyTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (!mounted) return;
      ref.read(gameProvider.notifier).checkDailyPenalties();
      ref.read(gameProvider.notifier).runAutoVerifications();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    mainTabRequest.removeListener(_onTabRequest);
    _dailyTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Au retour dans l'app (après une promenade ou l'écran d'autorisation
    // d'accès à l'usage), on refait tout de suite les contrôles silencieux.
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(gameProvider.notifier).checkDailyPenalties();
      ref.read(gameProvider.notifier).runAutoVerifications(force: true);
    }
  }

  /// Ouvre l'onglet demandé par un autre écran (écran Compétences, par ex.).
  void _onTabRequest() {
    final index = mainTabRequest.value;
    if (index == null || !mounted) return;
    mainTabRequest.value = null;
    setState(() => _currentIndex = index);
  }

  void _onAppReady() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(gameProvider.notifier).checkDailyPenalties();
      // Contrôle silencieux des quêtes à capteur : aucune autorisation demandée.
      ref.read(gameProvider.notifier).runAutoVerifications();
      _scheduleReminders();
      _maybeAskNotificationPermission();
      // Pas de connexion réseau automatique au démarrage sans compte lié
      // (F-Droid : zéro traçage). Les fonctions en ligne déclenchent la
      // synchronisation quand l'utilisateur les ouvre.
      if (ref.read(gameProvider).isAccountLinked) {
        ref.read(gameProvider.notifier).syncWithServer();
      }
      if (context.mounted) {
        UpdateService.checkForUpdate(context);
      }
    });
  }

  /// Planifie les deux rappels quotidiens avec les heures choisies.
  void _scheduleReminders() {
    final t = ref.read(translationsProvider);
    final settings = ref.read(settingsProvider);
    NotificationService.scheduleDailyProactiveReminder(
      t,
      enabled: settings.questReminderEnabled,
      hour: settings.questReminderHour,
      minute: settings.questReminderMinute,
    );
    NotificationService.scheduleEveningEntryReminder(
      t,
      enabled: settings.eveningReminderEnabled,
      hour: settings.eveningReminderHour,
      minute: settings.eveningReminderMinute,
    );
  }

  /// Demande la permission une seule fois, après la première quête terminée.
  Future<void> _maybeAskNotificationPermission() async {
    if (OfflineManager.getData('notif_permission_asked') == true) return;
    final hasDone = ref
        .read(gameProvider)
        .quests
        .any((q) => q.status == QuestStatus.completed);
    if (!hasDone) return;
    if (await NotificationService.isAllowed()) {
      await OfflineManager.saveData('notif_permission_asked', true);
      return;
    }
    if (!mounted) return;
    final t = ref.read(translationsProvider);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(t.notifPermissionTitle),
        content: Text(t.notifPermissionBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(t.later),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(t.notifPermissionYes),
          ),
        ],
      ),
    );
    await OfflineManager.saveData('notif_permission_asked', true);
    if (accepted == true) {
      await NotificationService.requestPermission();
    }
  }

  void _setupWidgetListener() {
    platform.setMethodCallHandler((call) async {
      if (call.method == "triggerAction") {
        final action = call.arguments as String? ?? '';
        if (action == "com.arcom.life_rpg.ADD_QUEST") {
          _handleQuickAdd(null);
        } else if (action.startsWith("com.arcom.life_rpg.QUICK_ADD_")) {
          final diff = action.split("QUICK_ADD_").last;
          final difficulty = Difficulty.values.firstWhere(
            (d) => d.name.toUpperCase() == diff,
            orElse: () => Difficulty.easy,
          );
          _handleQuickAdd(difficulty);
        } else if (action.startsWith("TOGGLE_QUEST:")) {
          final questId = action.split("TOGGLE_QUEST:").last;
          if (questId.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                ref.read(gameProvider.notifier).toggleQuestStatus(questId);
              }
            });
          }
        }
      }
    });
  }

  Future<void> _checkInitialAction() async {
    try {
      final String? action = await platform.invokeMethod('getInitialAction');
      if (action == "com.arcom.life_rpg.ADD_QUEST") {
        _handleQuickAdd(null);
      } else if (action != null && action.startsWith("com.arcom.life_rpg.QUICK_ADD_")) {
        final diff = action.split("QUICK_ADD_").last;
        final difficulty = Difficulty.values.firstWhere(
          (d) => d.name.toUpperCase() == diff,
          orElse: () => Difficulty.easy,
        );
        _handleQuickAdd(difficulty);
      } else if (action != null && action.startsWith("TOGGLE_QUEST:")) {
        final questId = action.split("TOGGLE_QUEST:").last;
        if (questId.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              ref.read(gameProvider.notifier).toggleQuestStatus(questId);
            }
          });
        }
      }
    } on PlatformException catch (e) {
      debugPrint("Erreur lors de la récupération de l'action initiale: ${e.message}");
    }
  }

  void _handleQuickAdd(Difficulty? difficulty) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        showAddQuestDialog(context, initialDifficulty: difficulty);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider);

    final coins = ref.watch(gameProvider.select((s) => s.user.coins));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Life RPG'),
        actions: [
          IconButton(
            icon: const Icon(Icons.bar_chart),
            tooltip: t.weeklySummary,
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const WeeklySummaryScreen())),
          ),
          IconButton(
            tooltip: t.shop,
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const ShopScreen())),
            icon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('💰', style: TextStyle(fontSize: 16)),
                const SizedBox(width: 2),
                Text('$coins',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
      // Cinq onglets seulement : Paris et Guilde sont dans « Autres ».
      // TickerMode coupe les animations (personnage qui respire, etc.) des
      // onglets cachés : elles ne consomment plus d'images par seconde.
      body: IndexedStack(index: _currentIndex, children: [
        TickerMode(enabled: _currentIndex == 0, child: const HomeScreen()),
        TickerMode(enabled: _currentIndex == 1, child: const QuestsScreen()),
        TickerMode(enabled: _currentIndex == 2, child: const CalendarScreen()),
        TickerMode(enabled: _currentIndex == 3, child: const SkillsScreen()),
        TickerMode(enabled: _currentIndex == 4, child: const OthersScreen()),
      ]),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        type: BottomNavigationBarType.fixed,
        items: [
          BottomNavigationBarItem(icon: const Icon(Icons.home), label: t.profile),
          BottomNavigationBarItem(icon: const Icon(Icons.assignment), label: t.quests),
          BottomNavigationBarItem(icon: const Icon(Icons.calendar_month), label: t.calendar),
          BottomNavigationBarItem(icon: const Icon(Icons.trending_up), label: t.skills),
          BottomNavigationBarItem(icon: const Icon(Icons.more_horiz), label: t.others),
        ],
      ),
    );
  }
}
