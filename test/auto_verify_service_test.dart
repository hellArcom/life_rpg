import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/core/auto_verify.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/services/auto_verify_service.dart';

const MethodChannel _verifyChannel =
    MethodChannel('com.arcom.life_rpg/auto_verify');
const MethodChannel _locationChannel =
    MethodChannel('com.arcom.life_rpg/location');
const EventChannel _locationEvents =
    EventChannel('com.arcom.life_rpg/location_events');

Quest _quest(
  QuestVerification verification,
  int target, {
  String app = '',
}) {
  return Quest(
    id: 'q1',
    title: 'Test',
    description: '',
    difficulty: Difficulty.easy,
    category:
        SkillCategory(id: '1', label: 'Physique', iconName: 'fitness_center'),
    verification: verification,
    verifyTarget: target,
    verifyApp: app,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(_verifyChannel, null);
    messenger.setMockMethodCallHandler(_locationChannel, null);
    messenger.setMockStreamHandler(_locationEvents, null);
  });

  group('Podomètre', () {
    test("demande l'autorisation puis lit les pas du jour", () async {
      final calls = <String>[];
      var allowed = false;
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'stepsToday':
            return allowed ? 640 : -1;
          case 'requestActivityRecognition':
            allowed = true;
            return true;
        }
        return null;
      });

      final quest = _quest(QuestVerification.steps, 500);
      final silent =
          await AutoVerifyService.check(quest, requestPermission: false);
      expect(silent.result, VerifyResult.needsPermission);
      expect(calls, ['stepsToday']);

      final outcome = await AutoVerifyService.check(quest);
      expect(outcome.result, VerifyResult.done);
      expect(outcome.current, 640);
      expect(outcome.target, 500);
      expect(outcome.ratio, 1);
      expect(calls, [
        'stepsToday',
        'stepsToday',
        'requestActivityRecognition',
        'stepsToday',
      ]);
    });

    test('autorisation refusée : needsPermission', () async {
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        if (call.method == 'stepsToday') return -1;
        if (call.method == 'requestActivityRecognition') return false;
        return null;
      });
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.steps, 100),
      );
      expect(outcome.result, VerifyResult.needsPermission);
    });

    test('capteur absent : unavailable', () async {
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        if (call.method == 'stepsToday') return null;
        return null;
      });
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.steps, 100),
      );
      expect(outcome.result, VerifyResult.unavailable);
    });

    test('objectif non atteint : progress', () async {
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        if (call.method == 'stepsToday') return 40;
        return null;
      });
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.steps, 100),
      );
      expect(outcome.result, VerifyResult.progress);
      expect(outcome.current, 40);
      expect(outcome.target, 100);
      expect(outcome.ratio, closeTo(0.4, 0.0001));
    });
  });

  group("Temps d'écran", () {
    test("demande l'accès à l'usage puis lit les minutes", () async {
      var allowed = false;
      var opened = 0;
      var minutes = 42;
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        switch (call.method) {
          case 'hasUsageAccess':
            return allowed;
          case 'requestUsageAccess':
            opened++;
            return true;
          case 'appUsageMinutesToday':
            expect(call.arguments['package'], 'com.example.app');
            return minutes;
        }
        return null;
      });

      final quest = _quest(
        QuestVerification.screenTime,
        30,
        app: ' com.example.app ',
      );

      final silent =
          await AutoVerifyService.check(quest, requestPermission: false);
      expect(silent.result, VerifyResult.needsPermission);
      expect(opened, 0);

      final asked = await AutoVerifyService.check(quest);
      expect(asked.result, VerifyResult.needsPermission);
      expect(opened, 1);

      allowed = true;
      final done = await AutoVerifyService.check(quest);
      expect(done.result, VerifyResult.done);
      expect(done.current, 42);
      expect(done.target, 30);

      minutes = 12;
      final progress = await AutoVerifyService.check(quest);
      expect(progress.result, VerifyResult.progress);
      expect(progress.current, 12);
      expect(progress.target, 30);
    });

    test('paquet vide : unavailable sans appeler le natif', () async {
      var called = false;
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        called = true;
        return null;
      });
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.screenTime, 30),
      );
      expect(outcome.result, VerifyResult.unavailable);
      expect(called, isFalse);
    });

    test('accès accordé mais resultat nul : unavailable', () async {
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        switch (call.method) {
          case 'hasUsageAccess':
            return true;
          case 'appUsageMinutesToday':
            return null;
        }
        return null;
      });
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.screenTime, 30, app: 'com.example.app'),
      );
      expect(outcome.result, VerifyResult.unavailable);
    });

    test('accès accordé mais natif -1 : needsPermission', () async {
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        switch (call.method) {
          case 'hasUsageAccess':
            return true;
          case 'appUsageMinutesToday':
            return -1;
        }
        return null;
      });
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.screenTime, 30, app: 'com.example.app'),
      );
      expect(outcome.result, VerifyResult.needsPermission);
    });

    test('plateforme sans canal : unavailable', () async {
      messenger.setMockMethodCallHandler(_verifyChannel, null);
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.screenTime, 30, app: 'com.example.app'),
      );
      expect(outcome.result, VerifyResult.unavailable);
    });
  });

  group('Série sur une appli', () {
    test('lit les jours consécutifs et valide la cible', () async {
      var streak = 5;
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        switch (call.method) {
          case 'hasUsageAccess':
            return true;
          case 'appStreak':
            expect(call.arguments['package'], 'com.duolingo');
            return streak;
          case 'appUsageMinutesToday':
            fail('appUsageMinutesToday ne doit pas être appelé pour la série');
        }
        return null;
      });

      final quest = _quest(
        QuestVerification.appStreak,
        3,
        app: 'com.duolingo',
      );
      final done = await AutoVerifyService.check(quest);
      expect(done.result, VerifyResult.done);
      expect(done.current, 5);
      expect(done.target, 3);

      streak = 2;
      final progress = await AutoVerifyService.check(quest);
      expect(progress.result, VerifyResult.progress);
      expect(progress.current, 2);
    });

    test('résultat natif négatif : needsPermission', () async {
      messenger.setMockMethodCallHandler(_verifyChannel, (call) async {
        switch (call.method) {
          case 'hasUsageAccess':
            return true;
          case 'appStreak':
            return -1;
        }
        return null;
      });
      final outcome = await AutoVerifyService.check(
        _quest(QuestVerification.appStreak, 3, app: 'com.duolingo'),
      );
      expect(outcome.result, VerifyResult.needsPermission);
    });
  });

  group('GPS', () {
    late MockStreamHandlerEventSink sink;
    var listened = 0;
    var cancelled = 0;

    void mockLocation({
      bool enabled = true,
      String permission = 'granted',
      bool grantOnRequest = true,
      bool ready = true,
    }) {
      listened = 0;
      cancelled = 0;
      var currentPermission = permission;
      messenger.setMockMethodCallHandler(_locationChannel, (call) async {
        switch (call.method) {
          case 'locationServiceEnabled':
            return enabled;
          case 'checkPermission':
            return currentPermission;
          case 'requestPermission':
            if (grantOnRequest) currentPermission = 'granted';
            return currentPermission;
          case 'canTrackLocation':
            return ready && currentPermission == 'granted';
        }
        return null;
      });
      messenger.setMockStreamHandler(
        _locationEvents,
        MockStreamHandler.inline(
          onListen: (arguments, events) {
            listened++;
            sink = events;
          },
          onCancel: (arguments) {
            cancelled++;
          },
        ),
      );
    }

    test('service désactivé : unavailable', () async {
      mockLocation(enabled: false);
      final session = DistanceSession(
        questId: 'q1',
        targetMeters: 100,
        onUpdate: (_) {},
        onReached: (_) {},
      );
      final outcome = await session.start();
      expect(outcome.result, VerifyResult.unavailable);
      expect(session.isActive, isFalse);
    });

    test('autorisation refusée puis demandée', () async {
      mockLocation(permission: 'denied', grantOnRequest: false);
      final session = DistanceSession(
        questId: 'q1',
        targetMeters: 100,
        onUpdate: (_) {},
        onReached: (_) {},
      );
      final silent = await session.start(requestPermission: false);
      expect(silent.result, VerifyResult.needsPermission);
      expect(session.isActive, isFalse);

      final asked = await session.start();
      expect(asked.result, VerifyResult.needsPermission);
      expect(session.isActive, isFalse);
    });

    test('aucun fournisseur utilisable : unavailable', () async {
      mockLocation(ready: false);
      final session = DistanceSession(
        questId: 'q1',
        targetMeters: 100,
        onUpdate: (_) {},
        onReached: (_) {},
      );
      final outcome = await session.start();
      expect(outcome.result, VerifyResult.unavailable);
      expect(session.isActive, isFalse);
      expect(listened, 0);
    });

    test('demande accordée : la session démarre', () async {
      mockLocation(permission: 'denied', grantOnRequest: true);
      final session = DistanceSession(
        questId: 'q1',
        targetMeters: 100,
        onUpdate: (_) {},
        onReached: (_) {},
      );
      final outcome = await session.start();
      await pumpEventQueue();
      expect(outcome.result, VerifyResult.progress);
      expect(session.isActive, isTrue);
      expect(listened, 1);
      session.cancel();
      await pumpEventQueue();
      expect(cancelled, 1);
    });

    test('additionne les mètres et valide à la cible', () async {
      mockLocation();
      var updates = 0;
      var reached = 0;
      final session = DistanceSession(
        questId: 'q1',
        targetMeters: 20,
        onUpdate: (_) => updates++,
        onReached: (_) => reached++,
      );
      final outcome = await session.start();
      await pumpEventQueue();
      expect(outcome.result, VerifyResult.progress);

      sink.success({
        'latitude': 48.8566,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 1000000,
      });
      sink.success({
        'latitude': 48.8567,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 1004000,
      });
      await pumpEventQueue();
      expect(session.meters, closeTo(11.12, 0.3));
      expect(updates, 2);
      expect(reached, 0);

      sink.success({
        'latitude': 48.8568,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 1008000,
      });
      await pumpEventQueue();
      expect(reached, 1);
      expect(session.meters, greaterThanOrEqualTo(20));
      expect(session.isActive, isFalse);
      expect(cancelled, 1);
    });

    test('ignore les sauts GPS aberrants et les positions imprécises',
        () async {
      mockLocation();
      final session = DistanceSession(
        questId: 'q1',
        targetMeters: 1000,
        onUpdate: (_) {},
        onReached: (_) {},
      );
      await session.start();
      await pumpEventQueue();

      sink.success({
        'latitude': 48.8566,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 1000000,
      });
      // Saut de ~1,1 km en 1 seconde : ignoré.
      sink.success({
        'latitude': 48.8666,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 1001000,
      });
      // Position à 900 m de précision : ignorée.
      sink.success({
        'latitude': 48.8567,
        'longitude': 2.3522,
        'accuracy': 900.0,
        'time': 1005000,
      });
      await pumpEventQueue();
      expect(session.meters, 0);

      // Point valide suivant (~11 m du premier point, 8 s plus tard).
      sink.success({
        'latitude': 48.8567,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 1008000,
      });
      await pumpEventQueue();
      expect(session.meters, closeTo(11.12, 0.3));
      session.cancel();
      await pumpEventQueue();
    });

    test('deux sessions GPS reçoivent les mêmes positions', () async {
      mockLocation();
      final a = DistanceSession(
        questId: 'a',
        targetMeters: 1000,
        onUpdate: (_) {},
        onReached: (_) {},
      );
      final b = DistanceSession(
        questId: 'b',
        targetMeters: 1000,
        onUpdate: (_) {},
        onReached: (_) {},
      );
      await a.start();
      await b.start();
      await pumpEventQueue();
      // Un seul flux natif partagé : un seul « listen » côté Android.
      expect(listened, 1);

      sink.success({
        'latitude': 48.8566,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 2000000,
      });
      sink.success({
        'latitude': 48.8567,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 2004000,
      });
      await pumpEventQueue();
      expect(a.meters, closeTo(11.12, 0.3));
      expect(b.meters, closeTo(11.12, 0.3));

      a.cancel();
      await pumpEventQueue();
      expect(cancelled, 0);
      sink.success({
        'latitude': 48.8568,
        'longitude': 2.3522,
        'accuracy': 5.0,
        'time': 2008000,
      });
      await pumpEventQueue();
      expect(b.meters, closeTo(22.24, 0.5));
      b.cancel();
      await pumpEventQueue();
      expect(cancelled, 1);
    });

    test('haversine : distance connue', () {
      expect(DistanceSession.distanceInMeters(0, 0, 0, 0), 0);
      expect(
        DistanceSession.distanceInMeters(0, 0, 1, 0),
        closeTo(111195, 100),
      );
    });
  });
}
