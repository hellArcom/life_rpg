import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hive/hive.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/services/server_service.dart';

// This test verifies the APP side of the contract: that ServerService builds
// exactly the requests the server expects (per SERVER_API.md) and parses the
// documented responses correctly. flutter test fakes all real HTTP, so we use
// a MockClient and assert on the captured requests/responses. The server's own
// logic is covered separately by the Python test_client suite
// (Life_RPG_serveur) plus live curl smoke tests.

void main() {
  late Map<Uri, http.BaseRequest> captured;
  late List<http.BaseRequest> requests;
  late Future<http.Response> Function(http.BaseRequest) handler;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // FlutterSecureStorage has no test implementation; mock its method channel.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    // Init Hive manually (initFlutter needs path_provider, unavailable in tests)
    final dir = await Directory.systemTemp.createTemp('hive_test');
    Hive.init(dir.path);
    await Hive.openBox('game_data');
  });

  setUp(() {
    captured = {};
    requests = [];
    handler = (_) async => http.Response('{}', 200);
    ServerService.httpClient = MockClient((req) async {
      requests.add(req);
      captured[req.url] = req;
      return handler(req);
    });
  });

  Future<Map<String, dynamic>> bodyOf(http.BaseRequest req) async {
    final r = req as http.Request;
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  test('register posts to /api/v1/register with device_id + X-Device-ID header', () async {
    handler = (_) async => http.Response(jsonEncode({
      'status': 'created',
      'user_id': 1,
      'referral_code': 'ABC234XY',
      'referrals_count': 0,
    }), 201);
    final res = await ServerService.register('');
    expect(res!['status'], 'created');
    expect(res['referral_code'], 'ABC234XY');

    final regReq = requests.where((r) => r.url.path == '/api/v1/register').first;
    expect(regReq.method, 'POST');
    final body = await bodyOf(regReq);
    expect(body['device_id'], isA<String>());
    expect(regReq.headers['X-Device-ID'], body['device_id']);
  });

  test('ping returns pending_rewards list', () async {
    handler = (_) async => http.Response(jsonEncode({
      'status': 'ok',
      'last_active_at': '2026-08-10T00:00:00Z',
      'pending_rewards': [
        {'reward_id': 'rw_1', 'type': 'referral_referrer', 'coins': 250, 'freeze_days': 3, 'xp': 300}
      ],
    }), 200);
    final res = await ServerService.ping();
    expect(res!['status'], 'ok');
    expect((res['pending_rewards'] as List).first['coins'], 250);
    expect(requests.any((r) => r.url.path == '/api/v1/ping'), isTrue);
  });

  test('submitReferral returns status and sends code + device_id', () async {
    handler = (_) async => http.Response(jsonEncode({'status': 'ok'}), 200);
    final res = await ServerService.submitReferral('ABC234XY');
    expect(res!['status'], 'ok');
    final req = requests.where((r) => r.url.path == '/api/v1/referral/submit').first;
    final body = await bodyOf(req);
    expect(body['code'], 'ABC234XY');
    expect(body['device_id'], isA<String>());
  });

  test('searchLeaderboard encode q et lit rang + user_id', () async {
    handler = (_) async => http.Response(jsonEncode({
      'results': [
        {'username': 'Bob', 'level': 3, 'xp': 120, 'streak': 2, 'rank': 57, 'user_id': 9}
      ],
      'total': 1,
    }), 200);
    final res = await ServerService.searchLeaderboard('bo b');
    expect(res, hasLength(1));
    final req = requests.single;
    expect(req.url.path, '/api/v1/leaderboard/search');
    expect(req.url.queryParameters['q'], 'bo b');
    final entry = LeaderboardEntry.fromJson(res!.first);
    expect(entry.pseudo, 'Bob');
    expect(entry.rank, 57);
    expect(entry.userId, 9);
    expect(LeaderboardEntry.fromJson(entry.toJson()).rank, 57);
  });

  test('searchLeaderboard retombe sur /leaderboard si /search absent', () async {
    handler = (req) async {
      if (req.url.path == '/api/v1/leaderboard/search') {
        return http.Response(jsonEncode({'error': 'not found'}), 404);
      }
      return http.Response(
          jsonEncode({
            'leaderboard': [
              {'username': 'Alice', 'level': 5, 'xp': 500, 'streak': 4},
              {'username': 'Bob', 'level': 3, 'xp': 120, 'streak': 2, 'rank': 2, 'user_id': 9},
              {'username': 'Élise', 'level': 2, 'xp': 80, 'streak': 0},
            ],
            'total': 3,
          }),
          200);
    };
    final res = await ServerService.searchLeaderboard('bo');
    expect(res, hasLength(1));
    final entry = LeaderboardEntry.fromJson(res!.first);
    expect(entry.pseudo, 'Bob');
    expect(entry.rank, 2);
    expect(entry.userId, 9);
    final alice = await ServerService.searchLeaderboard('ALI');
    final aliceEntry = LeaderboardEntry.fromJson(alice!.first);
    expect(aliceEntry.pseudo, 'Alice');
    expect(aliceEntry.rank, 1);
    final elise = await ServerService.searchLeaderboard('elise');
    final eliseEntry = LeaderboardEntry.fromJson(elise!.first);
    expect(eliseEntry.pseudo, 'Élise');
    expect(eliseEntry.rank, 3);
  });

  test('getLeaderboard garde le rang global fourni par le serveur', () async {
    handler = (_) async => http.Response(jsonEncode({
      'leaderboard': [
        {'username': 'A', 'level': 9, 'xp': 900, 'streak': 4, 'rank': 1},
        {'username': 'B', 'level': 2, 'xp': 40, 'streak': 0, 'rank': 2},
      ],
      'total': 2,
    }), 200);
    final res = await ServerService.getLeaderboard();
    expect(res, hasLength(2));
    expect(requests.single.url.path, '/api/v1/leaderboard');
    expect(LeaderboardEntry.fromJson(res!.last).rank, 2);
  });

  test('fetchUpdate returns version info (GET, no body)', () async {
    handler = (_) async => http.Response(jsonEncode({
      'version': '9.9.9',
      'download_url': 'https://example.com',
      'release_notes': 'n',
      'mandatory': false,
    }), 200);
    final res = await ServerService.fetchUpdate();
    expect(res!['version'], '9.9.9');
    final req = requests.where((r) => r.url.path == '/api/v1/update').first;
    expect(req.method, 'GET');
  });

  test('getGuilds parses {"guilds": [...]}', () async {
    handler = (_) async => http.Response(jsonEncode({
      'guilds': [
        {'id': 1, 'name': 'G', 'join_type': 'open'}
      ]
    }), 200);
    final res = await ServerService.getGuilds();
    expect(res, isNotNull);
    expect(res!.length, 1);
    expect(res.first['name'], 'G');
  });

  test('silent failure: non-2xx response returns null (no throw)', () async {
    handler = (_) async => http.Response(jsonEncode({'error': 'forbidden'}), 403);
    final res = await ServerService.createGuild(
      name: 'X',
      description: 'd',
      joinType: GuildJoinType.open,
      minLevel: 0,
      maxMembers: 50,
    );
    expect(res, isNull);
  });

  test('E2E client-side encrypted sync roundtrip (gros état push -> pull -> decrypt)', () async {
    Map<String, dynamic>? pushed;
    Map<String, dynamic>? pulledBody;
    handler = (req) async {
      if (req is http.Request && req.url.path == '/api/v1/account/sync') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (body['mode'] == 'push') {
          pushed = body;
          return http.Response(jsonEncode({'message': 'ok'}), 200);
        }
        if (body['mode'] == 'pull' && pushed != null) {
          pulledBody = body;
          return http.Response(jsonEncode({
            'message': 'ok',
            'data': pushed!['data'],
            'iv': pushed!['iv'],
            'salt': pushed!['salt'],
            'encrypted': true,
          }), 200);
        }
      }
      return http.Response('{}', 200);
    };

    // Gros état (300 Ko) : le chiffrement/déchiffrement passe par un isolat et
    // doit rester exact pour les sauvegardes volumineuses.
    final localData = {
      'level': 7,
      'globalXp': 1234,
      'coins': 50,
      'streak': 3,
      'badgeIds': ['a', 'b'],
      'total_quests_completed': 10,
      'journal': 'x' * 300000,
    };
    await ServerService.syncData(localData, mode: 'push', password: 'pw123');

    // The request must have been encrypted (not sent in plaintext)
    expect(pushed, isNotNull);
    expect(pushed!['encrypted'], isTrue);
    expect(pushed!['data'], isNot(contains('level'))); // base64 blob

    final pull = await ServerService.syncData({}, mode: 'pull', password: 'pw123');
    expect(pull, isNotNull);
    expect(pull!['encrypted'], isTrue);
    // En pull, le client ne renvoie pas de blob chiffré inutile.
    expect(pulledBody, isNotNull);
    expect(pulledBody!['encrypted'], isTrue);
    expect(pulledBody!.containsKey('data'), isFalse);
    final decrypted = await ServerService.decryptSyncResponse(pull, 'pw123');
    expect(decrypted, isNotNull);
    expect(decrypted!['level'], 7);
    expect(decrypted['coins'], 50);
    expect(decrypted['badgeIds'], contains('a'));
    expect((decrypted['journal'] as String).length, 300000);
  });

  test('account link posts email/password/device_id', () async {
    handler = (_) async => http.Response(jsonEncode({'message': 'Compte lié avec succès'}), 200);
    final res = await ServerService.linkAccount(email: 'a@b.com', password: 'password123');
    expect(res!['message'], contains('lié'));
    final req = requests.where((r) => r.url.path == '/api/v1/account/link').first;
    final body = await bodyOf(req);
    expect(body['email'], 'a@b.com');
    expect(body['password'], 'password123');
    expect(body['device_id'], isA<String>());
  });

  // Régression "XP des classements jamais à jour" : la sync étant chiffrée
  // E2E, le serveur ne pouvait pas lire l'XP. L'app envoie maintenant les
  // statistiques publiques en clair à part du blob chiffré.
  test('syncData E2E envoie aussi les stats de classement en clair', () async {
    handler = (_) async => http.Response(jsonEncode({'message': 'Synchronisé'}), 200);
    await ServerService.syncData(
      {'level': 3, 'globalXp': 120, 'badgeIds': ['a']},
      mode: 'merge',
      password: 'secret-pass',
    );

    final req = requests.firstWhere((r) => r.url.path == '/api/v1/account/sync');
    final body = await bodyOf(req);
    expect(body['encrypted'], isTrue);
    expect(body['data'], isNot(contains('globalXp'))); // blob chiffré
    expect(body['stats'], {'level': 3, 'globalXp': 120, 'badgeIds': ['a']});
  });

  test('pushStats n\'envoie que les stats (mode push, sans sauvegarde)', () async {
    handler = (_) async => http.Response(jsonEncode({'message': 'Synchronisé'}), 200);
    await ServerService.pushStats({'level': 4, 'globalXp': 200});

    final req = requests.firstWhere((r) => r.url.path == '/api/v1/account/sync');
    final body = await bodyOf(req);
    // 'push' : une baisse d'XP doit atteindre le classement (pas de maximum).
    expect(body['mode'], 'push');
    expect(body['stats'], {'level': 4, 'globalXp': 200});
    expect(body.containsKey('data'), isFalse);
    expect(body['device_id'], isA<String>());
  });
}
