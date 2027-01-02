import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import '../core/auto_verify.dart';
import '../models/game_models.dart';

/// Lecture des capteurs pour la validation automatique des quêtes.
///
/// Aucune autorisation n'est demandée au démarrage : les demandes partent
/// uniquement quand l'utilisateur lance une vérification lui-même. Un contrôle
/// silencieux ([AutoVerifyService.check] avec `requestPermission: false`) ne
/// demande rien et se contente de lire une autorisation déjà accordée.
class AutoVerifyService {
  static const MethodChannel _channel =
      MethodChannel('com.arcom.life_rpg/auto_verify');

  /// Pas comptés depuis minuit, `-1` si l'autorisation manque, `null` si le
  /// capteur ou la plateforme ne répond pas.
  static Future<int?> stepsToday() async {
    try {
      return await _channel.invokeMethod<int>('stepsToday');
    } catch (_) {
      return null;
    }
  }

  /// Demande l'autorisation d'activité physique. `false` si refusée.
  static Future<bool> requestActivityRecognition() async {
    try {
      return await _channel.invokeMethod<bool>('requestActivityRecognition') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// `true` accordé, `false` refusé, `null` si la plateforme ne répond pas.
  static Future<bool?> usageAccessStatus() async {
    try {
      return await _channel.invokeMethod<bool>('hasUsageAccess') ?? false;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return false;
    }
  }

  /// Ouvre l'écran système qui permet d'accorder l'accès aux stats d'usage.
  static Future<bool> openUsageAccessSettings() async {
    try {
      return await _channel.invokeMethod<bool>('requestUsageAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Minutes d'usage de [package] aujourd'hui (`-1` = autorisation manquante).
  static Future<int?> appUsageMinutesToday(String package) async {
    if (package.isEmpty) return null;
    try {
      return await _channel.invokeMethod<int>(
        'appUsageMinutesToday',
        {'package': package},
      );
    } catch (_) {
      return null;
    }
  }

  /// Jours consécutifs d'usage de [package] (`-1` = autorisation manquante).
  static Future<int?> appStreak(String package) async {
    if (package.isEmpty) return null;
    try {
      return await _channel.invokeMethod<int>('appStreak', {'package': package});
    } catch (_) {
      return null;
    }
  }

  /// Contrôle une quête. Aucun affichage : l'appelant décide quoi montrer.
  static Future<VerifyOutcome> check(
    Quest quest, {
    bool requestPermission = true,
  }) async {
    final target = quest.verifyTarget;
    if (target <= 0) return const VerifyOutcome(VerifyResult.unavailable);
    switch (quest.verification) {
      case QuestVerification.none:
        return const VerifyOutcome(VerifyResult.unavailable);
      case QuestVerification.distance:
        // Mesuré pendant une session GPS (voir [DistanceSession]).
        return const VerifyOutcome(VerifyResult.progress);
      case QuestVerification.steps:
        return _checkSteps(target, requestPermission);
      case QuestVerification.screenTime:
      case QuestVerification.appStreak:
        return _checkUsage(quest, target, requestPermission);
    }
  }

  static Future<VerifyOutcome> _checkSteps(
    int target,
    bool requestPermission,
  ) async {
    var steps = await stepsToday();
    if (steps != null && steps < 0) {
      if (!requestPermission) {
        return const VerifyOutcome(VerifyResult.needsPermission);
      }
      final granted = await requestActivityRecognition();
      if (!granted) {
        return const VerifyOutcome(VerifyResult.needsPermission);
      }
      steps = await stepsToday();
      if (steps != null && steps < 0) {
        return const VerifyOutcome(VerifyResult.needsPermission);
      }
    }
    if (steps == null) return const VerifyOutcome(VerifyResult.unavailable);
    return VerifyOutcome(
      isVerifyTargetReached(steps, target)
          ? VerifyResult.done
          : VerifyResult.progress,
      current: steps,
      target: target,
    );
  }

  static Future<VerifyOutcome> _checkUsage(
    Quest quest,
    int target,
    bool requestPermission,
  ) async {
    if (quest.verifyApp.trim().isEmpty) {
      return const VerifyOutcome(VerifyResult.unavailable);
    }
    final allowed = await usageAccessStatus();
    if (allowed == null) {
      return const VerifyOutcome(VerifyResult.unavailable);
    }
    if (!allowed) {
      if (requestPermission) await openUsageAccessSettings();
      return const VerifyOutcome(VerifyResult.needsPermission);
    }
    final value = quest.verification == QuestVerification.screenTime
        ? await appUsageMinutesToday(quest.verifyApp.trim())
        : await appStreak(quest.verifyApp.trim());
    if (value == null) {
      return const VerifyOutcome(VerifyResult.unavailable);
    }
    if (value < 0) {
      return const VerifyOutcome(VerifyResult.needsPermission);
    }
    return VerifyOutcome(
      isVerifyTargetReached(value, target)
          ? VerifyResult.done
          : VerifyResult.progress,
      current: value,
      target: target,
    );
  }
}

/// Session GPS facultative : additionne les mètres parcourus jusqu'à la cible.
///
/// Rien n'est bloquant : la session s'arrête quand l'utilisateur le veut et la
/// quête reste validable à la main.
///
/// La position vient du canal natif `com.arcom.life_rpg/location`, qui utilise
/// le `LocationManager` d'Android. Aucune bibliothèque Google n'est utilisée.
class DistanceSession {
  static const MethodChannel _locationChannel =
      MethodChannel('com.arcom.life_rpg/location');
  static const EventChannel _locationEvents =
      EventChannel('com.arcom.life_rpg/location_events');

  /// Un seul flux natif partagé : deux sessions GPS ouvertes en même temps
  /// recevaient chacune « listen », et le capteur natif ne gardait que le
  /// dernier abonné. L'autre session ne recevait alors plus aucune position.
  static Stream<dynamic>? _sharedPositions;
  static Stream<dynamic> get _positions =>
      _sharedPositions ??= _locationEvents.receiveBroadcastStream();

  final String questId;
  final int targetMeters;
  final void Function(DistanceSession session) onUpdate;
  final void Function(DistanceSession session) onReached;

  double meters = 0;

  double? _lastLatitude;
  double? _lastLongitude;
  int? _lastTimeMs;
  StreamSubscription<dynamic>? _subscription;
  bool _reached = false;

  /// Au-delà, une position est trop imprécise ou un saut est irréaliste.
  static const double _maxAccuracyMeters = 500;
  static const double _maxSpeedMetersPerSecond = 50; // 180 km/h

  DistanceSession({
    required this.questId,
    required this.targetMeters,
    required this.onUpdate,
    required this.onReached,
  });

  bool get isActive => _subscription != null;

  /// Ouvre le suivi GPS. Renvoie [VerifyResult.progress] si la session démarre.
  Future<VerifyOutcome> start({bool requestPermission = true}) async {
    try {
      final enabled = await _locationChannel
          .invokeMethod<bool>('locationServiceEnabled');
      if (enabled != true) {
        return const VerifyOutcome(VerifyResult.unavailable);
      }
      var permission = await _locationChannel
              .invokeMethod<String>('checkPermission') ??
          'denied';
      if (permission != 'granted' && requestPermission) {
        permission = await _locationChannel
                .invokeMethod<String>('requestPermission') ??
            'denied';
      }
      if (permission != 'granted') {
        return const VerifyOutcome(VerifyResult.needsPermission);
      }
      // Vérifie qu'un fournisseur utilisable existe vraiment (GPS avec
      // autorisation précise, ou réseau) avant d'annoncer que ça tourne.
      final ready = await _locationChannel
              .invokeMethod<bool>('canTrackLocation') ??
          false;
      if (!ready) {
        return const VerifyOutcome(VerifyResult.unavailable);
      }
      _subscription = _positions.listen(
        _onPosition,
        onError: (_) {},
      );
      return const VerifyOutcome(VerifyResult.progress);
    } catch (_) {
      return const VerifyOutcome(VerifyResult.unavailable);
    }
  }

  void _onPosition(dynamic event) {
    if (event is! Map) return;
    final latitude = (event['latitude'] as num?)?.toDouble();
    final longitude = (event['longitude'] as num?)?.toDouble();
    if (latitude == null || longitude == null) return;
    final accuracy = (event['accuracy'] as num?)?.toDouble() ?? 0;
    if (accuracy > _maxAccuracyMeters) return;
    final timeMs = (event['time'] as num?)?.toInt();
    if (timeMs != null && _lastTimeMs != null && timeMs <= _lastTimeMs!) {
      return; // Position en double ou plus ancienne : on l'ignore.
    }
    final previousLatitude = _lastLatitude;
    final previousLongitude = _lastLongitude;
    if (previousLatitude != null && previousLongitude != null) {
      final segment = distanceInMeters(
        previousLatitude,
        previousLongitude,
        latitude,
        longitude,
      );
      if (timeMs != null && _lastTimeMs != null) {
        final seconds = (timeMs - _lastTimeMs!) / 1000.0;
        if (seconds > 0 && segment / seconds > _maxSpeedMetersPerSecond) {
          return; // Saut GPS aberrant (immeuble, dernier point connu...).
        }
      }
      meters += segment;
    }
    _lastLatitude = latitude;
    _lastLongitude = longitude;
    _lastTimeMs = timeMs ?? _lastTimeMs;
    onUpdate(this);
    if (!_reached && targetMeters > 0 && meters >= targetMeters) {
      _reached = true;
      cancel();
      onReached(this);
      return;
    }
  }

  void cancel() {
    _subscription?.cancel();
    _subscription = null;
  }

  /// Distance en mètres entre deux points (formule de haversine).
  static double distanceInMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = _radians(lat2 - lat1);
    final dLon = _radians(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_radians(lat1)) *
            math.cos(_radians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _radians(double degrees) => degrees * math.pi / 180.0;
}
