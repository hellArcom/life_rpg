import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../core/translations.dart';

class NotificationService {
  /// Clé du ScaffoldMessenger global, branchée dans `MaterialApp`.
  /// Elle sert à afficher les messages dans l'app au lieu d'une notification
  /// système quand l'app est ouverte.
  static final GlobalKey<ScaffoldMessengerState> messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static Future<void> init() async {
    if (kIsWeb) return; // notif pas faites pour le web donc skip

    await AwesomeNotifications().initialize(
      'resource://mipmap/launcher_icon', // Utiliser icon app
      [
        NotificationChannel(
          channelKey: 'quests',
          channelName: 'Quêtes',
          channelDescription: 'Notifications pour les quêtes',
          defaultColor: Colors.purple,
          ledColor: Colors.white,
          importance: NotificationImportance.Max,
        ),
        NotificationChannel(
          channelKey: 'bets',
          channelName: 'Paris',
          channelDescription: 'Notifications pour les paris',
          defaultColor: Colors.amber,
          ledColor: Colors.amber,
          importance: NotificationImportance.High,
        ),
        NotificationChannel(
          channelKey: 'feedback',
          channelName: 'Feedback',
          channelDescription: 'Notifications d\'encouragement',
          defaultColor: Colors.green,
          ledColor: Colors.green,
          importance: NotificationImportance.Default,
        ),
        NotificationChannel(
          channelKey: 'guild_chat',
          channelName: 'Chat Guilde',
          channelDescription: 'Notifications pour les messages de guilde',
          defaultColor: Colors.blue,
          ledColor: Colors.blue,
          importance: NotificationImportance.High,
        )
      ],
      debug: kDebugMode,
    );

    // La permission n'est plus demandée au démarrage, sans explication :
    // l'app la demande après la première quête terminée.
  }

  /// Vrai si l'utilisateur accepte déjà les notifications.
  static Future<bool> isAllowed() async {
    if (kIsWeb) return false;
    try {
      return await AwesomeNotifications().isNotificationAllowed();
    } catch (_) {
      return false;
    }
  }

  /// Demande la permission, après un message qui explique pourquoi.
  static Future<void> requestPermission() async {
    if (kIsWeb) return;
    try {
      await AwesomeNotifications().requestPermissionToSendNotifications();
    } catch (_) {}
  }

  static Future<void> scheduleQuestReminder(
    String id,
    String title,
    DateTime scheduledDate,
    Translations t,
  ) async {
    if (kIsWeb) return;
    if (scheduledDate.isBefore(DateTime.now())) return;

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: id.hashCode & 0x7FFFFFFF,
        channelKey: 'quests',
        title: t.notif('questReminderTitle'),
        body: title,
        notificationLayout: NotificationLayout.Default,
      ),
      schedule: NotificationCalendar.fromDate(date: scheduledDate),
    );
  }

  /// Message d'encouragement.
  ///
  /// Quand l'app est ouverte, il s'affiche seulement dans l'app (bandeau),
  /// avec le son déjà joué par l'action. Une notification système n'est créée
  /// que si l'app est en arrière-plan.
  static Future<void> showFeedback(String title, String body) async {
    if (kIsWeb) return;
    final appOpen = _isAppOpen;
    final messenger = messengerKey.currentState;
    if (appOpen) {
      if (messenger == null) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title.isNotEmpty)
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            if (body.isNotEmpty) Text(body),
          ],
        ),
        duration: const Duration(seconds: 3),
      ));
      return;
    }
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: DateTime.now().millisecondsSinceEpoch % 2147483647,
        channelKey: 'feedback',
        title: title,
        body: body,
      ),
    );
  }

  /// Affiche une notification pour un message de guilde reçu en background.
  /// App ouverte : le message est déjà dans le chat, rien à signaler.
  static Future<void> showGuildMessageNotification({
    required String guildName,
    required String senderName,
    required String message,
    required String guildId,
  }) async {
    if (kIsWeb) return;
    if (_isAppOpen) return;
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: DateTime.now().millisecondsSinceEpoch % 2147483647,
        channelKey: 'guild_chat',
        title: '$guildName • $senderName',
        body: message,
        notificationLayout: NotificationLayout.Default,
        payload: {'guild_id': guildId, 'type': 'guild_message'},
      ),
    );
  }

  /// Vrai quand l'application est visible par l'utilisateur.
  ///
  /// Au démarrage, l'état passe brièvement par `inactive` : le traiter comme
  /// « fermée » faisait partir les messages de feedback en notification
  /// système juste après l'ouverture de l'app.
  static bool get _isAppOpen {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
  }

  static Future<void> cancelReminder(String id) async {
    if (kIsWeb) return;
    await AwesomeNotifications().cancel(id.hashCode & 0x7FFFFFFF);
  }

  static Future<void> scheduleDailyProactiveReminder(
    Translations t, {
    required bool enabled,
    required int hour,
    required int minute,
  }) async {
    if (kIsWeb) return;
    if (!enabled) {
      await AwesomeNotifications().cancel(9999);
      return;
    }
    // Récurrent : sans "repeats", le rappel du soir n'existe que le jour où
    // l'application est ouverte.
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: 9999,
        channelKey: 'quests',
        title: t.notif('proactiveTitle'),
        body: t.notif('proactiveBody'),
        notificationLayout: NotificationLayout.Default,
      ),
      schedule: NotificationCalendar(
        hour: hour, minute: minute, second: 0, repeats: true,
      ),
    );
  }

  static Future<void> scheduleEveningEntryReminder(
    Translations t, {
    required bool enabled,
    required int hour,
    required int minute,
  }) async {
    if (kIsWeb) return;
    if (!enabled) {
      await AwesomeNotifications().cancel(8888);
      return;
    }
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: 8888,
        channelKey: 'feedback',
        title: t.notif('eveningReminderTitle'),
        body: t.notif('eveningReminderBody'),
        notificationLayout: NotificationLayout.Default,
      ),
      schedule: NotificationCalendar(
        hour: hour, minute: minute, second: 0, repeats: true,
      ),
    );
  }
}
