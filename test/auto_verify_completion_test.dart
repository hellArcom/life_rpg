import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_rpg_dev/core/auto_verify.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';

/// Une quête validée par un capteur doit être cochée et donner de l'XP, même
/// créée à l'instant : le délai anti-triche de 3 minutes ne s'applique pas.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('verifyQuest et la passe silencieuse valident une quête podomètre',
      () async {
    const channel = MethodChannel('com.arcom.life_rpg/auto_verify');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'stepsToday') return 500;
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);
    final category = container.read(gameProvider).categories.first;

    Quest buildQuest(String id) => Quest(
          id: id,
          title: 'Marcher',
          description: '',
          difficulty: Difficulty.easy,
          category: category,
          verification: QuestVerification.steps,
          verifyTarget: 100,
        );

    notifier.addQuest(buildQuest('steps-1'));
    final outcome = await notifier.verifyQuest('steps-1');
    expect(outcome.result, VerifyResult.done);
    final after = container.read(gameProvider).quests
        .firstWhere((q) => q.id == 'steps-1');
    expect(after.status, QuestStatus.completed);

    notifier.addQuest(buildQuest('steps-2'));
    await notifier.runAutoVerifications();
    final silent = container.read(gameProvider).quests
        .firstWhere((q) => q.id == 'steps-2');
    expect(silent.status, QuestStatus.completed);
  });

  test('verifyQuest GPS suit la distance et valide à la cible', () async {
    const locationChannel = MethodChannel('com.arcom.life_rpg/location');
    const locationEvents =
        EventChannel('com.arcom.life_rpg/location_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(locationChannel, (call) async {
      switch (call.method) {
        case 'locationServiceEnabled':
          return true;
        case 'checkPermission':
          return 'granted';
        case 'canTrackLocation':
          return true;
      }
      return null;
    });
    late MockStreamHandlerEventSink sink;
    messenger.setMockStreamHandler(
      locationEvents,
      MockStreamHandler.inline(
        onListen: (arguments, events) => sink = events,
      ),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(locationChannel, null);
      messenger.setMockStreamHandler(locationEvents, null);
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);
    final category = container.read(gameProvider).categories.first;
    notifier.addQuest(Quest(
      id: 'gps-1',
      title: 'Courir',
      description: '',
      difficulty: Difficulty.easy,
      category: category,
      verification: QuestVerification.distance,
      verifyTarget: 20,
    ));

    final outcome = await notifier.verifyQuest('gps-1');
    expect(outcome.result, VerifyResult.progress);
    await pumpEventQueue();
    expect(notifier.hasDistanceSession('gps-1'), isTrue);

    for (final point in [
      (48.8566, 1000000),
      (48.8567, 1004000),
      (48.8568, 1008000),
    ]) {
      sink.success({
        'latitude': point.$1,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': point.$2,
      });
    }
    await pumpEventQueue();

    expect(notifier.hasDistanceSession('gps-1'), isFalse);
    final quest = container.read(gameProvider).quests
        .firstWhere((q) => q.id == 'gps-1');
    expect(quest.status, QuestStatus.completed);
  });

  test('cocher une quête GPS à la main arrête la session', () async {
    const locationChannel = MethodChannel('com.arcom.life_rpg/location');
    const locationEvents =
        EventChannel('com.arcom.life_rpg/location_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(locationChannel, (call) async {
      switch (call.method) {
        case 'locationServiceEnabled':
          return true;
        case 'checkPermission':
          return 'granted';
        case 'canTrackLocation':
          return true;
      }
      return null;
    });
    messenger.setMockStreamHandler(
      locationEvents,
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(locationChannel, null);
      messenger.setMockStreamHandler(locationEvents, null);
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);
    final category = container.read(gameProvider).categories.first;
    notifier.addQuest(Quest(
      id: 'gps-2',
      title: 'Marcher',
      description: '',
      difficulty: Difficulty.easy,
      category: category,
      verification: QuestVerification.distance,
      verifyTarget: 1000,
    ));
    await notifier.verifyQuest('gps-2');
    await pumpEventQueue();
    expect(notifier.hasDistanceSession('gps-2'), isTrue);

    expect(notifier.toggleQuestStatus('gps-2', skipCooldown: true), isTrue);
    expect(notifier.hasDistanceSession('gps-2'), isFalse);
  });

  test('la validation capteur coche la quête et donne l\'XP', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameProvider.notifier);
    final category = container.read(gameProvider).categories.first;

    notifier.addQuest(Quest(
      id: 'auto-1',
      title: 'Marcher',
      description: '',
      difficulty: Difficulty.easy,
      category: category,
      verification: QuestVerification.steps,
      verifyTarget: 100,
    ));

    // Création manuelle juste après : le délai anti-triche bloque.
    expect(notifier.toggleQuestStatus('auto-1'), isFalse);
    expect(container.read(gameProvider).quests.first.status, QuestStatus.todo);

    // Le capteur est la preuve : la quête est cochée et l'XP tombe.
    final xpBefore = container.read(gameProvider).user.globalXp;
    expect(notifier.toggleQuestStatus('auto-1', skipCooldown: true), isTrue);

    final after = container.read(gameProvider);
    expect(after.quests.first.status, QuestStatus.completed);
    expect(after.user.globalXp, greaterThan(xpBefore));
  });
}
