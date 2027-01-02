import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:life_rpg_dev/core/data_migration.dart';
import 'package:life_rpg_dev/core/offline_manager.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/services/ai_service.dart';
import 'package:life_rpg_dev/services/chat_service.dart';
import 'package:life_rpg_dev/services/server_service.dart';
import 'package:life_rpg_dev/services/update_service.dart';
import 'package:life_rpg_dev/ui/screens/update_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pointycastle/digests/sha256.dart' as pc_digest;
import 'package:pointycastle/key_derivators/api.dart' as pc_kd_api;
import 'package:pointycastle/key_derivators/pbkdf2.dart' as pc_pbkdf2;
import 'package:pointycastle/macs/hmac.dart' as pc_hmac;

/// Tests complets de la partie réseau et stockage de l'app :
///  - couche réseau `ServerService` (toutes les routes, en-têtes, erreurs) ;
///  - chiffrement de bout en bout (AES-256-GCM + PBKDF2) avant envoi serveur ;
///  - messages de guilde chiffrés (AES-GCM, rotation de clés, ancien format) ;
///  - base locale Hive (sauvegarde, relecture, migration, corruption) ;
///  - intégration réelle : serveur Flask local + base SQLite + requêtes HTTP
///    réelles via `ServerService`. Ce dernier groupe est ignoré proprement si
///    le dossier `Life_RPG_serveur` ou son environnement Python manque.
const String _testDeviceId = '0123456789abcdef0123456789abcdef';

final Map<String, String> _secureStore = {};

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

List<int> _hexBytes(String hex) => [
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];

/// Reproduit le format chiffré du client (AES-256-GCM + PBKDF2-SHA256) pour
/// simuler un blob enregistré par un autre appareil.
Map<String, String> _encryptFromDevice({
  required String deviceId,
  required Map<String, dynamic> data,
  required String password,
}) {
  final saltBytes = List<int>.generate(16, (i) => (i * 7 + 3) & 0xff);
  final salt = base64Encode(saltBytes);
  final derivator =
      pc_pbkdf2.PBKDF2KeyDerivator(pc_hmac.HMac(pc_digest.SHA256Digest(), 64))
        ..init(pc_kd_api.Pbkdf2Parameters(
            Uint8List.fromList(salt.codeUnits), 600000, 32));
  final keyBytes = derivator.process(Uint8List.fromList(password.codeUnits));
  final iv = encrypt.IV.fromSecureRandom(12);
  final encrypter = encrypt.Encrypter(
      encrypt.AES(encrypt.Key(keyBytes), mode: encrypt.AESMode.gcm));
  final plaintext = jsonEncode({
    'data': data,
    'aad': 'user:$deviceId:ts:${DateTime.now().millisecondsSinceEpoch}',
  });
  final encrypted = encrypter.encrypt(plaintext, iv: iv);
  return {
    'data': base64Encode(encrypted.bytes),
    'iv': base64Encode(iv.bytes),
    'salt': salt,
  };
}

String? _findServerDir() {
  const candidates = [
    // Serveur API de l'app mobile (séparé du serveur du site web).
    '../Life_RPG_serveur_app',
    'Life_RPG_serveur_app',
    '../../Life_RPG_serveur_app',
    // Ancien emplacement (serveur non séparé), gardé en secours.
    '../Life_RPG_serveur',
    'Life_RPG_serveur',
    '../../Life_RPG_serveur',
  ];
  for (final candidate in candidates) {
    if (File('$candidate/app.py').existsSync() &&
        File('$candidate/models.py').existsSync()) {
      return Directory(candidate).absolute.path;
    }
  }
  return null;
}

String? _findServerPython(String serverDir) {
  final candidates = [
    '$serverDir/venv/bin/python',
    '$serverDir/venv/bin/python3',
    'python3',
  ];
  for (final candidate in candidates) {
    try {
      if (candidate != 'python3' && !File(candidate).existsSync()) continue;
      final probe = Process.runSync(candidate, [
        '-c',
        'import flask, flask_sqlalchemy, flask_socketio, flask_limiter, '
            'flask_talisman, flask_cors, eventlet',
      ]);
      if (probe.exitCode == 0) return candidate;
    } catch (_) {
      // Candidat suivant.
    }
  }
  return null;
}

const String _sqliteDumpScript = r'''
import json, sqlite3, sys
con = sqlite3.connect(sys.argv[1])
con.row_factory = sqlite3.Row
row = con.execute("SELECT * FROM user WHERE email = ?", (sys.argv[2],)).fetchone()
print(json.dumps(dict(row) if row else None))
''';

/// Client HTTP réel : flutter_test bloque les requêtes réseau par défaut.
class _RealHttpOverrides extends HttpOverrides {}

/// Envoie une requête HTTP réelle vers le serveur Flask local, hors du blocage
/// HTTP de `flutter_test`.
Future<http.Response> _sendReal(http.Request forwarded) {
  return HttpOverrides.runZoned(
    () async {
      final client = http.Client();
      try {
        final streamed = await client.send(forwarded);
        final bytes = await streamed.stream.toBytes();
        return http.Response.bytes(bytes, streamed.statusCode,
            headers: streamed.headers);
      } finally {
        client.close();
      }
    },
    createHttpClient: (context) =>
        _RealHttpOverrides().createHttpClient(context),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final serverDir = _findServerDir();
  final serverPython = serverDir == null ? null : _findServerPython(serverDir);
  final liveSkipReason = serverDir == null || serverPython == null
      ? 'Serveur Flask local ou dépendances Python indisponibles'
      : null;

  late Directory hiveDir;
  final List<http.Request> captured = [];
  late Future<http.Response> Function(http.Request) responder;
  late String deviceId;

  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = call.arguments is Map
            ? Map<String, dynamic>.from(call.arguments as Map)
            : const <String, dynamic>{};
        final key = args['key']?.toString();
        switch (call.method) {
          case 'read':
            return key == null ? null : _secureStore[key];
          case 'write':
            if (key != null) _secureStore[key] = '${args['value']}';
            return null;
          case 'delete':
            if (key != null) _secureStore.remove(key);
            return null;
          case 'containsKey':
            return key != null && _secureStore.containsKey(key);
          case 'readAll':
            return Map<String, String>.from(_secureStore);
          case 'deleteAll':
            _secureStore.clear();
            return null;
        }
        return null;
      },
    );

    hiveDir = await Directory.systemTemp.createTemp('liferpg_network_db_');
    Hive.init(hiveDir.path);
    await Hive.openBox('game_data');
  });

  tearDownAll(() async {
    if (Hive.isBoxOpen('game_data')) {
      await Hive.box('game_data').close();
    }
    await hiveDir.delete(recursive: true);
  });

  setUp(() async {
    if (!Hive.isBoxOpen('game_data')) {
      await Hive.openBox('game_data');
    }
    await Hive.box('game_data').clear();
    _secureStore
      ..clear()
      ..['device_id_secure'] = _testDeviceId;
    ServerService.resetRegistrationCache();
    captured.clear();
    responder = (_) async => _json(<String, dynamic>{});
    ServerService.httpClient = MockClient((req) async {
      captured.add(req);
      return responder(req);
    });
    deviceId = await ServerService.ensureDeviceId();
  });

  http.Request lastRequest() => captured.last;

  void expectRequest(
    http.Request req, {
    required String method,
    required String path,
    String? query,
  }) {
    expect(req.method, method);
    expect(req.url.path, path);
    if (query != null) expect(req.url.query, query);
    expect(req.headers['X-Device-ID'], deviceId);
    expect(req.url.toString(), startsWith(ServerService.baseUrl));
  }

  Map<String, dynamic> bodyOf(http.Request req) =>
      jsonDecode(req.body) as Map<String, dynamic>;

  // ======================================================================
  // 1. Couche réseau : contrat HTTP de ServerService
  // ======================================================================
  group('Réseau — appareil, inscription et mise à jour', () {
    test('identifiant d\'appareil : 32 hexadécimaux, stable, envoyé en en-tête',
        () async {
      expect(deviceId, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(await ServerService.ensureDeviceId(), deviceId);
      responder = (_) async => _json({'status': 'ok'});
      await ServerService.ping();
      expectRequest(lastRequest(), method: 'POST', path: '/api/v1/ping');
      expect(lastRequest().headers['Content-Type'],
          startsWith('application/json'));
    });

    test('register : corps, code de parrainage optionnel et état persisté',
        () async {
      responder = (_) async => _json({
            'status': 'created',
            'user_id': 1,
            'referral_code': 'ABC234XY',
            'referrals_count': 0,
          }, status: 201);
      final res = await ServerService.register('ABC234XY');
      expect(res, isNotNull);
      expect(res!['referral_code'], 'ABC234XY');

      var req = lastRequest();
      expectRequest(req, method: 'POST', path: '/api/v1/register');
      var body = bodyOf(req);
      expect(body['device_id'], deviceId);
      expect(body['referral_code'], 'ABC234XY');
      expect(body['platform'], isA<String>());
      expect(body['app_version'], isA<String>());
      expect(await ServerService.isRegistered(), isTrue);
      expect(OfflineManager.getData('server_registered'), isTrue);

      responder = (_) async => _json({'status': 'existing'}, status: 200);
      await ServerService.register('');
      body = bodyOf(lastRequest());
      expect(body.containsKey('referral_code'), isFalse);
    });

    test('ping et referral/submit : corps et réponses', () async {
      responder = (req) async {
        if (req.url.path == '/api/v1/ping') {
          return _json({
            'status': 'ok',
            'last_active_at': '2026-12-29T00:00:00Z',
            'pending_rewards': [
              {
                'reward_id': 'rw_1',
                'type': 'referral_referrer',
                'coins': 250,
                'freeze_days': 3,
                'xp': 300,
              }
            ],
          });
        }
        return _json({'status': 'ok'});
      };
      final ping = await ServerService.ping();
      expect(ping!['status'], 'ok');
      expect((ping['pending_rewards'] as List).single['coins'], 250);
      expectRequest(lastRequest(), method: 'POST', path: '/api/v1/ping');
      expect(bodyOf(lastRequest())['device_id'], deviceId);

      final referral = await ServerService.submitReferral('XYZ234AB');
      expect(referral!['status'], 'ok');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/referral/submit');
      expect(
          bodyOf(lastRequest()), {'device_id': deviceId, 'code': 'XYZ234AB'});
    });

    test('mise à jour, documents légaux et healthCheck', () async {
      responder = (req) async {
        switch (req.url.path) {
          case '/api/v1/update':
            return _json({
              'version': '1.2.3',
              'download_url': 'https://example.org/app.apk',
              'release_notes': 'notes',
              'mandatory': false,
            });
          case '/api/v1/legal':
            return _json({'terms': 'CGU', 'privacy': 'Confidentialité'});
          default:
            return _json({'status': 'ok'});
        }
      };
      expect((await ServerService.fetchUpdate())!['version'], '1.2.3');
      expectRequest(lastRequest(), method: 'GET', path: '/api/v1/update');
      expect((await ServerService.fetchLegalDocuments())!['terms'], 'CGU');
      expectRequest(lastRequest(), method: 'GET', path: '/api/v1/legal');
      final health = await ServerService.healthCheck();
      expect(health!['status'], 'ok');
      expectRequest(lastRequest(), method: 'POST', path: '/api/v1/ping');

      responder = (_) async => _json({'error': 'indisponible'}, status: 503);
      expect(await ServerService.healthCheck(), isNull);
    });

    test('erreurs réseau : silence total (non-2xx, JSON cassé, exception)',
        () async {
      responder = (_) async => _json({'error': 'refusé'}, status: 403);
      expect(await ServerService.ping(), isNull);
      expect(await ServerService.getLeaderboard(), isNull);
      expect(await ServerService.fetchUpdate(), isNull);
      expect(await ServerService.fetchLegalDocuments(), isNull);

      responder = (_) async => http.Response('<html>pas du JSON</html>', 200);
      expect(await ServerService.register(''), isNull);
      expect(await ServerService.getGuilds(), isNull);
      expect(await ServerService.fetchUpdate(), isNull);

      responder = (_) async => throw SocketException('hors ligne');
      expect(await ServerService.ping(), isNull);
      expect(await ServerService.syncData({'level': 1}), isNull);
      expect(await ServerService.deleteGuildQuest('7', '4'), isNull);
    });
  });

  // ======================================================================
  // 2. Comptes, RGPD et synchronisation
  // ======================================================================
  group('Comptes, RGPD et synchronisation (contrat serveur)', () {
    test('créer, lier et délier un compte en stockant le mot de passe',
        () async {
      responder = (_) async => _json({
            'message': 'Compte créé et lié',
            'user_id': 4,
            'username': 'héros',
          }, status: 201);
      final reg = await ServerService.registerAccount(
          email: 'a@example.com', username: 'héros', password: 'password123');
      expect(reg!['message'], 'Compte créé et lié');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/register');
      expect(bodyOf(lastRequest()), {
        'email': 'a@example.com',
        'username': 'héros',
        'password': 'password123',
        'device_id': deviceId,
      });
      expect(await ServerService.getUserPassword(), 'password123');

      responder = (_) async => _json({'message': 'Compte lié avec succès'});
      final linked = await ServerService.linkAccount(
          email: 'b@example.com', password: 'password456');
      expect(linked!['message'], contains('lié'));
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/link');
      expect(bodyOf(lastRequest()), {
        'email': 'b@example.com',
        'password': 'password456',
        'device_id': deviceId,
      });
      expect(await ServerService.getUserPassword(), 'password456');

      // Un échec ne remplace pas le mot de passe stocké.
      responder =
          (_) async => _json({'error': 'Identifiants incorrects'}, status: 401);
      expect(
          await ServerService.linkAccount(
              email: 'b@example.com', password: 'mauvais'),
          isNull);
      expect(await ServerService.getUserPassword(), 'password456');

      responder =
          (_) async => _json({'error': 'Email déjà utilisé'}, status: 400);
      expect(
          await ServerService.registerAccount(
              email: 'c@example.com', username: 'abc', password: 'password789'),
          isNull);
      expect(await ServerService.getUserPassword(), 'password456');

      // Délier exige le mot de passe stocké.
      responder = (_) async => _json({'message': 'Compte dissocié'});
      final unlink = await ServerService.unlinkAccount();
      expect(unlink!['message'], 'Compte dissocié');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/unlink');
      expect(bodyOf(lastRequest()),
          {'device_id': deviceId, 'password': 'password456'});
      expect(await ServerService.getUserPassword(), isNull);

      // Sans mot de passe stocké : aucun appel réseau.
      final before = captured.length;
      expect(await ServerService.unlinkAccount(), isNull);
      expect(captured.length, before);

      expect(await ServerService.unlinkAccount(passwordOverride: 'autrepass'),
          isNotNull);
      expect(bodyOf(lastRequest())['password'], 'autrepass');
    });

    test('RGPD : modifications de compte, export et suppression', () async {
      responder = (_) async => _json({'message': 'ok'});
      await ServerService.updatePassword(
          currentPassword: 'ancien123', newPassword: 'nouveau123');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/update-password');
      expect(bodyOf(lastRequest()), {
        'device_id': deviceId,
        'current_password': 'ancien123',
        'new_password': 'nouveau123',
      });

      await ServerService.updateEmail(
          password: 'nouveau123', newEmail: 'new@example.com');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/update-email');
      expect(bodyOf(lastRequest()), {
        'device_id': deviceId,
        'password': 'nouveau123',
        'new_email': 'new@example.com',
      });

      await ServerService.updateUsername(
          password: 'nouveau123', newUsername: 'NouveauPseudo');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/update-username');
      expect(bodyOf(lastRequest()), {
        'device_id': deviceId,
        'password': 'nouveau123',
        'new_username': 'NouveauPseudo',
      });

      responder = (req) async {
        if (req.url.path == '/api/v1/account/export') {
          return _json({
            'account': {'username': 'NouveauPseudo'},
            'encrypted_sync_data': {'has_encrypted_data': true},
          });
        }
        return _json(
            {'message': 'Toutes vos données ont été supprimées avec succès'});
      };
      final exported = await ServerService.exportUserData();
      expect(exported!['account']['username'], 'NouveauPseudo');
      expectRequest(lastRequest(),
          method: 'GET', path: '/api/v1/account/export');
      expect(exported['encrypted_sync_data']['has_encrypted_data'], isTrue);

      final deleted =
          await ServerService.deleteUserData(password: 'nouveau123');
      expect(deleted!['message'], contains('supprimées'));
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/delete-data');
      expect(bodyOf(lastRequest()),
          {'device_id': deviceId, 'password': 'nouveau123'});
    });

    test('sync non chiffrée, mode pull et statut de synchronisation', () async {
      responder = (req) async {
        if (req.url.path == '/api/v1/account/sync/status') {
          return _json(
              {'linked': true, 'last_sync_at': null, 'username': 'Héros'});
        }
        if (req.url.path == '/api/v1/account/sync') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['mode'] == 'pull') {
            return _json({
              'message': 'Synchronisé',
              'data': {'level': 2, 'globalXp': 150},
              'last_sync_at': '2026-12-29T00:00:00Z',
            });
          }
          return _json({'message': 'Synchronisé'});
        }
        return _json({});
      };
      await ServerService.syncData({'level': 2, 'globalXp': 150},
          mode: 'merge');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/sync');
      expect(bodyOf(lastRequest()), {
        'device_id': deviceId,
        'mode': 'merge',
        'data': {'level': 2, 'globalXp': 150},
      });

      final pull = await ServerService.syncData({'level': 9}, mode: 'pull');
      final pullBody = bodyOf(lastRequest());
      expect(pullBody['mode'], 'pull');
      expect(pullBody['data'], {'level': 9});
      expect(pull!['data'], {'level': 2, 'globalXp': 150});
      expect(await ServerService.decryptSyncResponse(pull, 'peu importe'),
          {'level': 2, 'globalXp': 150});

      await ServerService.pushStats({'level': 4, 'globalXp': 200});
      expect(bodyOf(lastRequest()), {
        'device_id': deviceId,
        'mode': 'push',
        'stats': {'level': 4, 'globalXp': 200},
      });

      final status = await ServerService.getSyncStatus();
      expect(status!['linked'], isTrue);
      expect(status['username'], 'Héros');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/account/sync/status');
      expect(bodyOf(lastRequest()), {'device_id': deviceId});
    });
  });

  // ======================================================================
  // 3. Classement, profils et guildes
  // ======================================================================
  group('Classement, profils et guildes', () {
    test('classement, recherche encodée et profils', () async {
      responder = (req) async {
        if (req.url.path == '/api/v1/leaderboard') {
          return _json({
            'leaderboard': [
              {
                'rank': 1,
                'user_id': 9,
                'username': 'Élise',
                'level': 5,
                'xp': 500,
                'streak': 3,
                'coins': 20,
              },
              {
                'rank': 2,
                'user_id': 10,
                'username': 'Bob',
                'level': 2,
                'xp': 40,
                'streak': 0,
                'coins': 5,
              },
            ],
            'total': 2,
          });
        }
        if (req.url.path == '/api/v1/leaderboard/search') {
          return _json({
            'results': [
              {
                'rank': 1,
                'user_id': 9,
                'username': 'Élise',
                'level': 5,
                'xp': 500,
                'streak': 3,
                'coins': 20,
              }
            ],
            'total': 1,
          });
        }
        if (req.url.path == '/api/v1/users/9/profile') {
          return _json({'id': 9, 'username': 'Élise', 'level': 5, 'xp': 500});
        }
        return _json({'error': 'introuvable'}, status: 404);
      };
      final board = await ServerService.getLeaderboard();
      expect(board, hasLength(2));
      expect(board!.first['rank'], 1);
      expectRequest(lastRequest(), method: 'GET', path: '/api/v1/leaderboard');

      final search = await ServerService.searchLeaderboard('  Élise  ');
      expect(search, hasLength(1));
      expect(search!.single['username'], 'Élise');
      expectRequest(lastRequest(),
          method: 'GET',
          path: '/api/v1/leaderboard/search',
          query: 'q=%C3%89lise');

      final before = captured.length;
      expect(await ServerService.searchLeaderboard('   '), isEmpty);
      expect(captured.length, before);

      final profile = await ServerService.getUserProfile('9');
      expect(profile!['username'], 'Élise');
      expectRequest(lastRequest(),
          method: 'GET', path: '/api/v1/users/9/profile');

      final byPseudo = await ServerService.getUserProfileByPseudo('élise');
      expect(byPseudo!['id'], 9);
      expect(
          captured[captured.length - 2].url.path, '/api/v1/leaderboard/search');
      expect(captured.last.url.path, '/api/v1/users/9/profile');

      // Serveur ancien sans /search : repli sur la liste complète.
      responder = (req) async {
        if (req.url.path == '/api/v1/leaderboard') {
          return _json({
            'leaderboard': [
              {
                'rank': 2,
                'user_id': 10,
                'username': 'Bob',
                'level': 2,
                'xp': 40,
                'streak': 0,
                'coins': 5,
              }
            ],
            'total': 1,
          });
        }
        if (req.url.path == '/api/v1/users/10/profile') {
          return _json({'id': 10, 'username': 'Bob'});
        }
        return _json({'error': 'not found'}, status: 404);
      };
      final fallback = await ServerService.getUserProfileByPseudo('bob');
      expect(fallback!['username'], 'Bob');
      expect(captured.any((r) => r.url.path == '/api/v1/leaderboard'), isTrue);
      expect(await ServerService.getUserProfileByPseudo('inconnu'), isNull);
    });

    test('guildes : requêtes, corps et réponses', () async {
      responder = (req) async {
        switch (req.url.path) {
          case '/api/v1/guilds':
            return _json({
              'guilds': [
                {'id': 7, 'name': 'Les Braves'}
              ]
            });
          case '/api/v1/user/guilds':
            return _json({
              'guilds': [
                {'id': 7, 'name': 'Les Braves'}
              ]
            });
          case '/api/v1/guilds/7/logs':
            return _json({
              'logs': [
                {'id': 1}
              ]
            });
          case '/api/v1/guilds/7/quests':
            return req.method == 'GET'
                ? _json({
                    'quests': [
                      {'id': 3, 'title': 'Donjon'}
                    ]
                  })
                : _json({'message': 'créée'});
          case '/api/v1/guilds/leaderboard':
            return _json({
              'leaderboard': [
                {'id': 7, 'name': 'Les Braves', 'xp': 900}
              ]
            });
          case '/api/v1/user/invitations':
            return _json({
              'invitations': [
                {'id': 4, 'guild_id': 7}
              ]
            });
          case '/api/v1/guilds/7/members':
            return _json({
              'members': [
                {'username': 'Alice', 'role': 'chief'}
              ]
            });
          default:
            return _json({'message': 'ok'});
        }
      };
      expect((await ServerService.getGuilds())!.single['name'], 'Les Braves');
      expectRequest(lastRequest(), method: 'GET', path: '/api/v1/guilds');

      final created = await ServerService.createGuild(
        name: 'Les Braves',
        description: 'Entraide',
        joinType: GuildJoinType.criteria,
        minLevel: 3,
        maxMembers: 20,
        logoUrl: 'https://example.org/logo.png',
      );
      expect(created!['message'], 'ok');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/create');
      expect(bodyOf(lastRequest()), {
        'name': 'Les Braves',
        'description': 'Entraide',
        'join_type': 'criteria',
        'min_level': 3,
        'max_members': 20,
        'logo_url': 'https://example.org/logo.png',
        'device_id': deviceId,
      });

      await ServerService.joinGuild('7');
      expectRequest(lastRequest(), method: 'POST', path: '/api/v1/guilds/join');
      expect(bodyOf(lastRequest()), {'guild_id': '7', 'device_id': deviceId});

      await ServerService.updateGuild('7', name: 'Nouveau nom', maxMembers: 30);
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/update');
      expect(bodyOf(lastRequest()), {
        'device_id': deviceId,
        'name': 'Nouveau nom',
        'max_members': 30,
      });

      await ServerService.leaveGuild('7', showLog: false);
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/leave');
      expect(bodyOf(lastRequest()), {
        'guild_id': '7',
        'show_log': false,
        'device_id': deviceId,
      });

      await ServerService.kickMember('7', '42');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/kick');
      expect(bodyOf(lastRequest()), {'target_id': '42', 'device_id': deviceId});

      await ServerService.promoteMember('7', '42');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/promote');
      await ServerService.demoteMember('7', '42');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/demote');
      await ServerService.transferOwnership('7', '42');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/transfer');
      expect(bodyOf(lastRequest()), {'target_id': '42', 'device_id': deviceId});

      await ServerService.inviteToGuild('7', 'Bob');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/invite');
      expect(bodyOf(lastRequest()), {'username': 'Bob', 'device_id': deviceId});

      expect((await ServerService.getMyGuilds())!.single['id'], 7);
      expectRequest(lastRequest(), method: 'GET', path: '/api/v1/user/guilds');
      expect((await ServerService.getGuildDetail('7'))!['message'], 'ok');
      expectRequest(lastRequest(), method: 'GET', path: '/api/v1/guilds/7');
      expect(
          (await ServerService.getGuildMembers('7'))!['members'], hasLength(1));
      expectRequest(lastRequest(),
          method: 'GET', path: '/api/v1/guilds/7/members');
      expect((await ServerService.getGuildLogs('7', page: 3))!.single['id'], 1);
      expectRequest(lastRequest(),
          method: 'GET', path: '/api/v1/guilds/7/logs', query: 'page=3');

      await ServerService.getGuildChatKey('7');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/key');
      expect(bodyOf(lastRequest()), {'device_id': deviceId});

      expect(
          (await ServerService.getGuildQuests('7'))!.single['title'], 'Donjon');
      expectRequest(lastRequest(),
          method: 'GET', path: '/api/v1/guilds/7/quests');

      await ServerService.createGuildQuest(
          '7', 'Donjon', 'Vaincre le boss', 120, 30);
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/quests');
      expect(bodyOf(lastRequest()), {
        'title': 'Donjon',
        'description': 'Vaincre le boss',
        'xp_reward': 120,
        'coin_reward': 30,
        'device_id': deviceId,
      });

      await ServerService.completeGuildQuest('7', '3');
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/guilds/7/quests/3/complete');

      final deletion = await ServerService.deleteGuildQuest('7', '3');
      expect(deletion, isNotNull);
      expectRequest(lastRequest(),
          method: 'DELETE', path: '/api/v1/guilds/7/quests/3');

      expect((await ServerService.getGuildLeaderboard())!.single['xp'], 900);
      expectRequest(lastRequest(),
          method: 'GET', path: '/api/v1/guilds/leaderboard');
      expect((await ServerService.getMyInvitations())!.single['id'], 4);
      expectRequest(lastRequest(),
          method: 'GET', path: '/api/v1/user/invitations');

      await ServerService.respondToInvitation('4', true);
      expectRequest(lastRequest(),
          method: 'POST', path: '/api/v1/invitations/4/respond');
      expect(bodyOf(lastRequest()), {'accept': true, 'device_id': deviceId});

      // DELETE en erreur renvoie la carte d'erreur du serveur.
      responder = (_) async => _json({'error': 'interdit'}, status: 403);
      final failed = await ServerService.deleteGuildQuest('7', '3');
      expect(failed, isNotNull);
      expect(failed!['error'], isNotNull);
    });

    test('clés de chiffrement de guilde : stockage sécurisé et migration',
        () async {
      const key1 =
          '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
      const key2 =
          'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
      await ServerService.saveGuildEncryptionKey('7', key1);
      expect(await ServerService.getGuildEncryptionKey('7'), key1);

      await ServerService.saveGuildEncryptionKeys(
          '7', [key1, key2, 'trop-court', key1]);
      final keys = await ServerService.getGuildEncryptionKeys('7');
      expect(keys, containsAll([key1, key2]));
      expect(keys, hasLength(2));

      // Ancien format : une seule clé brute.
      _secureStore['guild_key_8'] = key1;
      expect(await ServerService.getGuildEncryptionKeys('8'), [key1]);

      _secureStore['guild_key_9'] = 'pas-une-cle';
      expect(await ServerService.getGuildEncryptionKeys('9'), isEmpty);
      await ServerService.saveGuildEncryptionKeys('10', ['invalide']);
      expect(await ServerService.getGuildEncryptionKeys('10'), isEmpty);

      await ServerService.clearGuildEncryptionKey('7');
      expect(await ServerService.getGuildEncryptionKeys('7'), isEmpty);
    });
  });

  // ======================================================================
  // 4. Chiffrement de bout en bout de la sauvegarde
  // ======================================================================
  group('Chiffrement de bout en bout (sauvegarde serveur)', () {
    test('push chiffré : rien de privé en clair, seules les stats publiques',
        () async {
      responder = (_) async => _json({'message': 'Synchronisé'});
      const secret = 'SECRET_QUETE_ULTRA_PRIVEE';
      final localData = <String, dynamic>{
        'user': {'pseudo': 'PseudoSecret', 'email': 'secret@example.com'},
        'quests': [
          {'id': 'q1', 'title': secret, 'description': 'note privée'}
        ],
        'private_note': 'SECRET_NOTE',
        'level': 7,
        'globalXp': 1234,
        'coins': 50,
        'streak': 3,
        'badgeIds': ['a', 'b'],
        'total_quests_completed': 10,
      };
      final res = await ServerService.syncData(localData,
          mode: 'push', password: 'MotDePasse!42');
      expect(res!['message'], 'Synchronisé');
      final req = lastRequest();
      expectRequest(req, method: 'POST', path: '/api/v1/account/sync');
      final body = bodyOf(req);
      expect(body['mode'], 'push');
      expect(body['encrypted'], isTrue);
      expect(body['data'], isA<String>());
      expect(base64Decode(body['data'] as String), isNotEmpty);
      expect(base64Decode(body['iv'] as String), hasLength(12));
      expect(base64Decode(body['salt'] as String), hasLength(16));
      expect(body['stats'], {
        'level': 7,
        'globalXp': 1234,
        'coins': 50,
        'streak': 3,
        'badgeIds': ['a', 'b'],
        'total_quests_completed': 10,
      });
      final rawBody = req.body;
      for (final private in [
        secret,
        'SECRET_NOTE',
        'PseudoSecret',
        'secret@example.com',
        'note privée',
        'MotDePasse!42',
        '"quests"',
      ]) {
        expect(rawBody.contains(private), isFalse,
            reason: '« $private » ne doit pas sortir en clair');
      }

      // Deux chiffrements identiques donnent des blobs différents.
      await ServerService.syncData(localData,
          mode: 'push', password: 'MotDePasse!42');
      final body2 = bodyOf(lastRequest());
      expect(body2['data'], isNot(body['data']));
      expect(body2['iv'], isNot(body['iv']));
      expect(body2['salt'], isNot(body['salt']));
    });

    test('pull chiffré : bon mot de passe, mauvais mot de passe et altération',
        () async {
      responder = (_) async => _json({'message': 'Synchronisé'});
      const password = 'MotDePasse!42';
      final localData = <String, dynamic>{
        'user': {'pseudo': 'PseudoSecret', 'globalXp': 987},
        'quests': [
          {'id': 'q1', 'title': 'Quête secrète'}
        ],
        'private_note': 'SECRET_NOTE',
        'level': 4,
        'globalXp': 987,
        'coins': 12,
        'streak': 2,
      };
      await ServerService.syncData(localData, mode: 'push', password: password);
      final pushed = bodyOf(lastRequest());
      final encryptedResponse = <String, dynamic>{
        'message': 'Synchronisé',
        'encrypted': true,
        'data': pushed['data'],
        'iv': pushed['iv'],
        'salt': pushed['salt'],
      };
      final clear =
          await ServerService.decryptSyncResponse(encryptedResponse, password);
      expect(clear, isNotNull);
      expect(clear!['private_note'], 'SECRET_NOTE');
      expect(clear['user']['pseudo'], 'PseudoSecret');
      expect(clear['quests'][0]['title'], 'Quête secrète');
      expect(clear['level'], 4);

      expect(
          await ServerService.decryptSyncResponse(
              encryptedResponse, 'MauvaisPass!42'),
          isNull);

      // Un octet du chiffré change : l'authentification GCM échoue.
      final bytes = base64Decode(pushed['data'] as String);
      bytes[bytes.length - 1] ^= 0x01;
      final tampered = Map<String, dynamic>.from(encryptedResponse)
        ..['data'] = base64Encode(bytes);
      expect(
          await ServerService.decryptSyncResponse(tampered, password), isNull);

      // Sel modifié : la clé dérivée change, le déchiffrement échoue.
      final badSalt = Map<String, dynamic>.from(encryptedResponse)
        ..['salt'] = base64Encode(List<int>.filled(16, 7));
      expect(
          await ServerService.decryptSyncResponse(badSalt, password), isNull);

      // Réponse incomplète ou non chiffrée.
      expect(
          await ServerService.decryptSyncResponse(
              {'encrypted': true, 'data': pushed['data']}, password),
          isNull);
    });

    test('sauvegarde chiffrée relue sur un autre appareil (réinstallation)',
        () async {
      const password = 'MotDePasse!42';
      final blob = _encryptFromDevice(
        deviceId: 'fedcba9876543210fedcba9876543210',
        data: {
          'user': {'pseudo': 'Voyageur', 'globalXp': 640},
          'quests': [
            {'id': 'q1', 'title': 'Quête restaurée'}
          ],
          'level': 6,
        },
        password: password,
      );
      final restored = await ServerService.decryptSyncResponse(
        {'encrypted': true, ...blob},
        password,
      );
      expect(restored, isNotNull);
      expect(restored!['user']['pseudo'], 'Voyageur');
      expect(restored['level'], 6);
      expect(restored['quests'][0]['title'], 'Quête restaurée');
    });
  });

  // ======================================================================
  // 5. Messages de guilde chiffrés
  // ======================================================================
  group('Messages de guilde chiffrés (AES-GCM)', () {
    const key =
        '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
    const otherKey =
        'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';

    test('aller-retour, IV aléatoire et mauvaise clé', () {
      const message = 'Bonjour la guilde, on part au donjon !';
      final first = ChatService.encryptMessage(message, key);
      final second = ChatService.encryptMessage(message, key);
      expect(first.split(':'), hasLength(2));
      expect(base64Decode(first.split(':')[0]), hasLength(12));
      expect(first, isNot(second));
      expect(first.contains(message), isFalse);
      expect(ChatService.decryptMessage(first, key), message);
      expect(ChatService.decryptMessage(first, otherKey), first);
      expect(() => ChatService.encryptMessage(message, 'trop-court'),
          throwsFormatException);
    });

    test('historique avec anciennes clés et ancien format mobile', () {
      expect(ChatService.decryptWithAvailableKeys('invalide', [key, otherKey]),
          isNull);

      final payload = ChatService.encryptMessage('Ancien message', key);
      expect(ChatService.decryptWithAvailableKeys(payload, [otherKey, key]),
          'Ancien message');

      // Ancien format mobile : base64(IV + chiffré), sans séparateur.
      final iv = encrypt.IV.fromSecureRandom(12);
      final encrypter = encrypt.Encrypter(encrypt.AES(
        encrypt.Key(Uint8List.fromList(_hexBytes(key))),
        mode: encrypt.AESMode.gcm,
      ));
      final encrypted = encrypter.encrypt('Format hérité', iv: iv);
      final legacy = base64Encode([...iv.bytes, ...encrypted.bytes]);
      expect(ChatService.decryptMessage(legacy, key), 'Format hérité');
    });

    test('sans connexion : aucun envoi et aucun plantage', () {
      ChatService.disconnect();
      expect(ChatService.isConnected, isFalse);
      expect(ChatService.sendMessage('Bonjour'), isFalse);
      ChatService.deleteMessage(42);
      ChatService.leaveCurrentRoom();
    });
  });

  // ======================================================================
  // 6. Assistant IA (réseau direct vers le fournisseur choisi)
  // ======================================================================
  group('Assistant IA (réseau)', () {
    const openAiZero = AiSettings(
      provider: AiProvider.openAiCompatible,
      baseUrl: 'https://api.example.org/v1',
      model: 'modele-test',
      minIntervalSeconds: 0,
    );

    test('OpenAI compatible : requête, clé en en-tête et lecture réponse',
        () async {
      http.Request? sent;
      AiService.httpClient = MockClient((req) async {
        sent = req;
        return _json({
          'choices': [
            {
              'message': {
                'content': [
                  {'text': 'Bonjour '},
                  {'text': 'aventurier'}
                ]
              }
            }
          ]
        });
      });
      final reply = await AiService.chat(
        settings: openAiZero.copyWith(baseUrl: 'https://api.example.org/v1/'),
        apiKey: '  sk-cle-secrete  ',
        systemPrompt: 'Tu es un coach.',
        userPrompt: 'Donne une quête.',
      );
      expect(reply.ok, isTrue);
      expect(reply.text, 'Bonjour aventurier');
      expect(
          sent!.url.toString(), 'https://api.example.org/v1/chat/completions');
      expect(sent!.headers['Authorization'], 'Bearer sk-cle-secrete');
      final body = jsonDecode(sent!.body) as Map<String, dynamic>;
      expect(body['model'], 'modele-test');
      expect(body['messages'], [
        {'role': 'system', 'content': 'Tu es un coach.'},
        {'role': 'user', 'content': 'Donne une quête.'},
      ]);
    });

    test('Gemini : requête, clé en en-tête et lecture réponse', () async {
      http.Request? sent;
      AiService.httpClient = MockClient((req) async {
        sent = req;
        return _json({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'Quête '},
                  {'text': 'du jour'}
                ]
              }
            }
          ]
        });
      });
      const gemini = AiSettings(
        provider: AiProvider.gemini,
        baseUrl: 'https://generativelanguage.example.org/v1beta/',
        model: 'gemini-test',
        minIntervalSeconds: 0,
      );
      final reply = await AiService.chat(
        settings: gemini,
        apiKey: 'cle-gemini',
        systemPrompt: 'Système',
        userPrompt: 'Utilisateur',
      );
      expect(reply.ok, isTrue);
      expect(reply.text, 'Quête du jour');
      expect(
        sent!.url.toString(),
        'https://generativelanguage.example.org/v1beta/models/gemini-test:generateContent',
      );
      expect(sent!.headers['x-goog-api-key'], 'cle-gemini');
      final body = jsonDecode(sent!.body) as Map<String, dynamic>;
      expect(body['system_instruction']['parts'][0]['text'], 'Système');
      expect(body['contents'][0]['parts'][0]['text'], 'Utilisateur');
    });

    test('réglages absents ou invalides : aucun appel réseau', () async {
      final requests = <http.Request>[];
      AiService.httpClient = MockClient((req) async {
        requests.add(req);
        return _json({});
      });
      final emptyKey = await AiService.chat(
          settings: openAiZero,
          apiKey: '   ',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(emptyKey.kind, AiErrorKind.notConfigured);
      final badUrl = await AiService.chat(
          settings: openAiZero.copyWith(baseUrl: 'pas une url'),
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(badUrl.kind, AiErrorKind.notConfigured);
      final emptyModel = await AiService.chat(
          settings: openAiZero.copyWith(model: '  '),
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(emptyModel.kind, AiErrorKind.notConfigured);
      expect(requests, isEmpty);
    });

    test('erreur fournisseur, réponse illisible et panne réseau', () async {
      const key = 'sk-tres-secrete';
      AiService.httpClient = MockClient((_) async => _json({
            'error': {'message': '$key ${'m' * 300}'}
          }, status: 429));
      final providerError = await AiService.chat(
          settings: openAiZero,
          apiKey: key,
          systemPrompt: 's',
          userPrompt: 'u');
      expect(providerError.ok, isFalse);
      expect(providerError.kind, AiErrorKind.provider);
      expect(providerError.detail.length, 200);
      expect(providerError.detail.contains(key), isFalse);
      expect(providerError.detail, startsWith('*** '));

      AiService.httpClient = MockClient(
          (_) async => http.Response('<html>pas du JSON</html>', 200));
      final badBody = await AiService.chat(
          settings: openAiZero,
          apiKey: key,
          systemPrompt: 's',
          userPrompt: 'u');
      expect(badBody.kind, AiErrorKind.provider);

      AiService.httpClient =
          MockClient((_) async => throw SocketException('hors ligne'));
      final offline = await AiService.chat(
          settings: openAiZero,
          apiKey: key,
          systemPrompt: 's',
          userPrompt: 'u');
      expect(offline.ok, isFalse);
      expect(offline.kind, AiErrorKind.network);
    });

    test('délai minimal entre deux requêtes et une seule requête à la fois',
        () async {
      AiService.httpClient = MockClient((_) async => _json({
            'choices': [
              {
                'message': {'content': 'ok'}
              }
            ]
          }));
      final first = await AiService.chat(
          settings: openAiZero,
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(first.ok, isTrue);

      final tooFast = await AiService.chat(
          settings: openAiZero.copyWith(minIntervalSeconds: 60),
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(tooFast.kind, AiErrorKind.cooldown);
      expect(tooFast.retryAfterSeconds, greaterThan(0));

      final gate = Completer<http.Response>();
      AiService.httpClient = MockClient((_) => gate.future);
      final pending = AiService.chat(
          settings: openAiZero,
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      await Future<void>.delayed(Duration.zero);
      final busy = await AiService.chat(
          settings: openAiZero,
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(busy.kind, AiErrorKind.busy);
      gate.complete(_json({
        'choices': [
          {
            'message': {'content': 'fini'}
          }
        ]
      }));
      expect((await pending).text, 'fini');
    });

    test('réponse UTF-8 sans charset et réflexion Gemini ignorée', () async {
      AiService.resetForTests();
      AiService.httpClient = MockClient(
          (_) async => http.Response.bytes(
                utf8.encode(jsonEncode({
                  'choices': [
                    {
                      'message': {'content': 'Quête déjà faite — café'}
                    }
                  ]
                })),
                200,
                headers: {'content-type': 'application/json'},
              ));
      final reply = await AiService.chat(
          settings: openAiZero,
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(reply.ok, isTrue);
      expect(reply.text, 'Quête déjà faite — café');

      const gemini = AiSettings(
        provider: AiProvider.gemini,
        baseUrl: 'https://gemini.example.org/v1beta',
        model: 'gemini-test',
        minIntervalSeconds: 0,
      );
      AiService.httpClient = MockClient(
          (_) async => http.Response.bytes(
                utf8.encode(jsonEncode({
                  'candidates': [
                    {
                      'content': {
                        'parts': [
                          {'text': 'brouillon', 'thought': true},
                          {'text': 'réponse finale'}
                        ]
                      }
                    }
                  ]
                })),
                200,
                headers: {'content-type': 'application/json'},
              ));
      final gem = await AiService.chat(
          settings: gemini,
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(gem.ok, isTrue);
      expect(gem.text, 'réponse finale');
    });

    test('serveur local sans clé, adresse complète et http distant refusé',
        () async {
      AiService.resetForTests();
      final requests = <http.Request>[];
      AiService.httpClient = MockClient((req) async {
        requests.add(req);
        return _json({
          'choices': [
            {
              'message': {'content': 'ok'}
            }
          ],
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'ok'}
                ]
              }
            }
          ]
        });
      });
      final local = await AiService.chat(
          settings: openAiZero.copyWith(
              baseUrl: 'http://127.0.0.1:11434/v1/chat/completions'),
          apiKey: '   ',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(local.ok, isTrue);
      expect(requests.single.url.toString(),
          'http://127.0.0.1:11434/v1/chat/completions');
      expect(requests.single.headers.containsKey('Authorization'), isFalse);

      const gemini = AiSettings(
        provider: AiProvider.gemini,
        baseUrl:
            'https://generativelanguage.example.org/v1beta/models/gemini-test:generateContent',
        model: 'gemini-test',
        minIntervalSeconds: 0,
      );
      final gem = await AiService.chat(
          settings: gemini,
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(gem.ok, isTrue);
      expect(
        requests.last.url.toString(),
        'https://generativelanguage.example.org/v1beta/models/gemini-test:generateContent',
      );

      final before = requests.length;
      final remoteHttp = await AiService.chat(
          settings: openAiZero.copyWith(baseUrl: 'http://api.example.org/v1'),
          apiKey: 'cle',
          systemPrompt: 's',
          userPrompt: 'u');
      expect(remoteHttp.kind, AiErrorKind.notConfigured);
      expect(requests.length, before);
    });

    test('clé API et réglages stockés localement (jamais dans les réglages)',
        () async {
      expect(AiService.loadSettings().provider, AiProvider.openAiCompatible);
      await AiService.saveSettings(const AiSettings(
        provider: AiProvider.gemini,
        baseUrl: 'https://exemple.org/v1beta',
        model: 'gemini-test',
        minIntervalSeconds: 60,
      ));
      final loaded = AiService.loadSettings();
      expect(loaded.provider, AiProvider.gemini);
      expect(loaded.baseUrl, 'https://exemple.org/v1beta');
      expect(loaded.model, 'gemini-test');
      expect(loaded.minIntervalSeconds, 60);
      expect(loaded.toJson().containsKey('apiKey'), isFalse);

      await AiService.saveKey('  cle-secrete  ');
      expect(await AiService.readKey(), 'cle-secrete');
      await AiService.saveKey('   ');
      expect(await AiService.readKey(), isNull);

      final tolerant = AiSettings.fromJson({
        'provider': 'inconnu',
        'baseUrl': 'ftp://x',
        'model': '',
        'minIntervalSeconds': 7,
      });
      expect(tolerant.provider, AiProvider.openAiCompatible);
      expect(tolerant.baseUrl, 'https://api.openai.com/v1');
      expect(tolerant.model, 'gpt-4o-mini');
      expect(tolerant.minIntervalSeconds, 12);
    });
  });

  // ======================================================================
  // 7. Mise à jour (réseau + contrôle de signature)
  // ======================================================================
  group('Mises à jour (réseau et signature)', () {
    const upstreamSignature =
        'D7DA0AAF54F83D2723BAA1AC4F007AC1F1EFAE18A9744B3289D538B4383B91FB';

    Widget buildCheckApp() => ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => UpdateService.checkForUpdate(context),
                  child: const Text('vérifier'),
                ),
              ),
            ),
          ),
        );

    testWidgets('propose une version plus récente pour un build officiel',
        (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'Life RPG',
        packageName: 'com.arcom.life_rpg',
        version: '1.0.1',
        buildNumber: '12',
        buildSignature: upstreamSignature,
      );
      final paths = <String>[];
      ServerService.httpClient = MockClient((req) async {
        paths.add(req.url.path);
        if (req.url.path == '/api/v1/update') {
          return _json({
            'version': '1.2.0',
            'download_url': 'https://example.org/app.apk',
            'release_notes': 'Nouveautés',
            'mandatory': false,
          });
        }
        return _json({});
      });
      await tester.pumpWidget(buildCheckApp());
      await tester.tap(find.text('vérifier'));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/v1/update'));
      expect(find.byType(UpdateScreen), findsOneWidget);
    });

    testWidgets('build F-Droid : aucun appel réseau et aucun écran',
        (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'Life RPG',
        packageName: 'com.arcom.life_rpg',
        version: '1.0.1',
        buildNumber: '12',
        buildSignature: upstreamSignature,
        installerStore: 'org.fdroid.fdroid',
      );
      final paths = <String>[];
      ServerService.httpClient = MockClient((req) async {
        paths.add(req.url.path);
        return _json({
          'version': '9.0.0',
          'download_url': 'https://example.org/app.apk',
        });
      });
      await tester.pumpWidget(buildCheckApp());
      await tester.tap(find.text('vérifier'));
      await tester.pumpAndSettle();
      expect(paths, isEmpty);
      expect(find.byType(UpdateScreen), findsNothing);
    });
  });

  // ======================================================================
  // 8. Base de données locale (Hive via OfflineManager)
  // ======================================================================
  group('Base de données locale (Hive)', () {
    test('sauvegarde, lecture, suppression et persistance après réouverture',
        () async {
      final data = <String, dynamic>{
        'user': {'uid': '1', 'pseudo': 'Arcom', 'globalXp': 1975, 'level': 5},
        'quests': [
          {'id': 'q1', 'title': 'Courir'}
        ],
        'dataVersion': currentDataVersion,
      };
      await OfflineManager.saveData('game_data', data);
      expect(OfflineManager.getData('game_data'), data);

      // Ferme puis rouvre la boîte : les données restent sur le disque.
      await Hive.box('game_data').close();
      await Hive.openBox('game_data');
      expect(OfflineManager.getData('game_data'), data);

      await OfflineManager.deleteData('game_data');
      expect(OfflineManager.getData('game_data'), isNull);
    });

    test('JSON corrompu : repli sur la sauvegarde puis silence', () async {
      final box = Hive.box('game_data');
      await box.put('game_data', '{pas du json');
      await box.put(
          'game_data_backup', jsonEncode({'level': 7, 'dataVersion': 1}));
      expect(
          OfflineManager.getData('game_data'), {'level': 7, 'dataVersion': 1});

      await box.put('game_data_backup', 'corrompu aussi');
      expect(OfflineManager.getData('game_data'), isNull);
    });

    test('ancienne base migrée sans perte puis relue', () async {
      final box = Hive.box('game_data');
      await box.put(
          'game_data',
          jsonEncode({
            'user': {'uid': '1', 'pseudo': 'Ancien', 'globalXp': 850},
            'quests': [
              {
                'id': 'q1',
                'title': 'Lire',
                'description': '',
                'difficulty': 2,
                'category': {'id': '2', 'label': 'Mental', 'parentId': null},
                'status': 0,
                'frequency': 1,
                'streak': 3,
                'lastStreakIncrementDate': '2025-01-01',
              }
            ],
            'categories': [
              {'id': '2', 'label': 'Mental', 'parentId': null}
            ],
          }));
      final raw = OfflineManager.getData('game_data') as Map<String, dynamic>;
      final migrated = migrateData(raw);
      expect(migrated['dataVersion'], currentDataVersion);
      final state = GameState.fromJson(migrated);
      expect(state.user.pseudo, 'Ancien');
      expect(state.user.globalXp, 850);
      expect(state.quests.single.difficulty, Difficulty.medium);
      expect(state.quests.single.frequency, QuestFrequency.daily);
      expect(state.quests.single.status, QuestStatus.todo);
      expect(
          ((migrated['categories'] as List).single as Map)
              .containsKey('parentId'),
          isFalse);
      expect((migrated['quests'] as List).single as Map,
          isNot(contains('streak')));
      expect(jsonEncode(migrateData(migrated)), jsonEncode(migrated));

      await OfflineManager.saveData('game_data', migrated);
      final reloaded =
          OfflineManager.getData('game_data') as Map<String, dynamic>;
      final state2 = GameState.fromJson(reloaded);
      expect(state2.quests.length, 1);
      expect(state2.user.globalXp, 850);
    });

    test('grosse sauvegarde (500 quêtes) relue sans perte', () async {
      final big = <String, dynamic>{
        'user': {'uid': '1', 'pseudo': 'Gros', 'globalXp': 5000, 'level': 10},
        'quests':
            List.generate(500, (i) => {'id': 'q_$i', 'title': 'Quête $i'}),
        'dataVersion': currentDataVersion,
      };
      await OfflineManager.saveData('game_data', big);
      final loaded =
          OfflineManager.getData('game_data') as Map<String, dynamic>;
      expect((loaded['quests'] as List), hasLength(500));
      expect((loaded['quests'] as List).last['title'], 'Quête 499');
    });
  });

  // ======================================================================
  // 9. Intégration réelle : serveur Flask + SQLite + réseau + E2E
  // ======================================================================
  group('Intégration réelle (Flask + SQLite + réseau + E2E)', () {
    Directory? tempDir;
    late String dbPath;
    Process? server;
    late int port;
    late StringBuffer serverLog;

    setUpAll(() async {
      if (serverDir == null || serverPython == null) return;
      tempDir = await Directory.systemTemp.createTemp('liferpg_live_');
      dbPath = '${tempDir!.path}/life_rpg_live.db';
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      port = probe.port;
      await probe.close();
      serverLog = StringBuffer();
      try {
        server = await Process.start(
          serverPython,
          ['app.py'],
          workingDirectory: serverDir,
          environment: {
            ...Platform.environment,
            'DATABASE_URL': 'sqlite:///$dbPath',
            'SECRET_KEY': '0123456789abcdef0123456789abcdef',
            'ADMIN_TOKEN': 'testadmin',
            'FORCE_HTTPS': 'False',
            'FLASK_ENV': 'development',
            'PORT': '$port',
          },
        );
      } catch (error) {
        await tempDir?.delete(recursive: true);
        fail('Impossible de démarrer le serveur Flask local : $error');
      }
      server!.stdout.transform(utf8.decoder).listen(serverLog.write);
      server!.stderr.transform(utf8.decoder).listen(serverLog.write);

      var ready = false;
      final deadline = DateTime.now().add(const Duration(seconds: 25));
      while (DateTime.now().isBefore(deadline)) {
        try {
          final socket = await Socket.connect(
            InternetAddress.loopbackIPv4,
            port,
            timeout: const Duration(milliseconds: 300),
          );
          socket.destroy();
          ready = true;
          break;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
      if (!ready) {
        server?.kill();
        await tempDir?.delete(recursive: true);
        fail('Le serveur Flask local n\'a pas démarré.\n$serverLog');
      }
    });

    tearDownAll(() async {
      if (serverDir == null || serverPython == null) return;
      final process = server;
      if (process != null) {
        process.kill();
        try {
          await process.exitCode.timeout(const Duration(seconds: 5));
        } catch (_) {
          process.kill(ProcessSignal.sigkill);
        }
      }
      final dir = tempDir;
      if (dir != null && await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });

    test('parcours complet : compte, sync chiffrée, SQLite, classement, RGPD',
        () async {
      final liveRequests = <http.Request>[];
      ServerService.httpClient = MockClient((req) async {
        liveRequests.add(req);
        final target = Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: port,
          path: req.url.path,
          query: req.url.hasQuery ? req.url.query : null,
        );
        final forwarded = http.Request(req.method, target);
        forwarded.headers.addAll(req.headers);
        forwarded.bodyBytes = req.bodyBytes;
        return _sendReal(forwarded);
      });

      final stamp = DateTime.now().microsecondsSinceEpoch;
      final username = 'e2e_$stamp';
      final email = 'e2e_$stamp@example.com';
      const password = 'StrongPass1!';

      // 1) Installation + création du compte lié.
      final registration = await ServerService.register('');
      expect(registration, isNotNull, reason: 'register\n$serverLog');
      expect(registration!['status'], 'created');
      expect(registration['referral_code'], isA<String>());

      final account = await ServerService.registerAccount(
        email: email,
        username: username,
        password: password,
      );
      expect(account, isNotNull, reason: 'registerAccount\n$serverLog');
      expect(account!['username'], username);
      expect(await ServerService.getUserPassword(), password);

      final health = await ServerService.healthCheck();
      expect(health, isNotNull, reason: 'healthCheck\n$serverLog');
      expect(health!['status'], anyOf('ok', 'registered'));

      // 2) Synchronisation chiffrée E2E.
      final marker = 'SECRET_QUETE_$stamp';
      final localData = <String, dynamic>{
        'user': {
          'pseudo': username,
          'email': email,
          'globalXp': 450,
          'level': 3,
          'coins': 80,
          'streak': 2,
        },
        'quests': [
          {'id': 'q1', 'title': marker, 'description': 'Données privées'}
        ],
        'private_note': '$marker-note',
        'level': 3,
        'globalXp': 450,
        'coins': 80,
        'streak': 2,
        'badgeIds': ['xp_1000'],
        'total_quests_completed': 5,
      };
      final push = await ServerService.syncData(localData,
          mode: 'push', password: password);
      expect(push, isNotNull, reason: 'sync push\n$serverLog');
      expect(push!['message'], isNotNull);

      final syncRequests = liveRequests
          .where((r) => r.url.path == '/api/v1/account/sync')
          .map((r) => jsonDecode(r.body) as Map<String, dynamic>)
          .toList();
      final pushedBody = syncRequests.firstWhere((b) => b['mode'] == 'push');
      expect(pushedBody['encrypted'], isTrue);
      expect(pushedBody['data'], isA<String>());
      final rawPush = jsonEncode(pushedBody);
      expect(rawPush.contains(marker), isFalse);
      expect(rawPush.contains(email), isFalse);
      expect(rawPush.contains(username), isFalse);
      expect(rawPush.contains(password), isFalse);

      // 3) Vérification directe de la base SQLite du serveur.
      final dump = await Process.run(
        serverPython!,
        ['-c', _sqliteDumpScript, dbPath, email],
      );
      expect(dump.exitCode, 0, reason: 'sqlite: ${dump.stderr}');
      final row =
          jsonDecode((dump.stdout as String).trim()) as Map<String, dynamic>?;
      expect(row, isNotNull, reason: 'compte absent de SQLite\n$serverLog');
      expect(row!['username'], username);
      expect(row['email'], email);
      expect(row['encrypted_data'], pushedBody['data']);
      expect(row['encrypted_data_iv'], pushedBody['iv']);
      expect(row['encrypted_data_salt'], pushedBody['salt']);
      expect(row['level'], 3);
      expect(row['xp'], 450);
      expect(row['coins'], 80);
      expect(row['streak'], 2);
      expect(row['total_quests_completed'], 5);
      expect('${row['badges']}', contains('xp_1000'));
      expect(jsonEncode(row), isNot(contains(marker)),
          reason: 'La base ne doit stocker que le chiffré');
      expect(await File(dbPath).exists(), isTrue);
      expect(await File(dbPath).length(), greaterThan(0));

      // Aucun fichier SQLite ne contient le texte privé en clair.
      for (final file in tempDir!.listSync().whereType<File>()) {
        final content =
            latin1.decode(await file.readAsBytes(), allowInvalid: true);
        expect(content.contains(marker), isFalse,
            reason: 'Texte en clair dans ${file.path}');
      }

      // 4) Relecture (pull) du blob stocké puis déchiffrement côté client.
      final pull = await ServerService.syncData(<String, dynamic>{},
          mode: 'pull', password: password);
      expect(pull, isNotNull, reason: 'sync pull\n$serverLog');
      expect(pull!['encrypted'], isTrue);
      expect(pull['data'], pushedBody['data']);
      final decrypted = await ServerService.decryptSyncResponse(pull, password);
      expect(decrypted, isNotNull);
      expect(decrypted!['private_note'], '$marker-note');
      expect((decrypted['user'] as Map)['email'], email);
      expect(((decrypted['quests'] as List).single as Map)['title'], marker);
      expect(await ServerService.decryptSyncResponse(pull, 'MauvaisPass9!'),
          isNull);

      // 4b) Restauration sur un second appareil (réinstallation) via l'API.
      Future<Map<String, dynamic>?> localPost(
          String path, Map<String, dynamic> body) async {
        final req = http.Request(
          'POST',
          Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path),
        )
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode(body);
        final resp = await _sendReal(req);
        if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
        return jsonDecode(resp.body) as Map<String, dynamic>;
      }

      const secondDevice = 'fedcba9876543210fedcba9876543210';
      final secondLink = await localPost('/api/v1/account/link', {
        'device_id': secondDevice,
        'email': email,
        'password': password,
      });
      expect(secondLink, isNotNull, reason: 'link second device\n$serverLog');
      final secondPull = await localPost('/api/v1/account/sync', {
        'device_id': secondDevice,
        'mode': 'pull',
        'encrypted': true,
      });
      expect(secondPull, isNotNull, reason: 'pull second device\n$serverLog');
      expect(secondPull!['encrypted'], isTrue);
      final restoredOtherDevice =
          await ServerService.decryptSyncResponse(secondPull, password);
      expect(restoredOtherDevice, isNotNull);
      expect(((restoredOtherDevice!['quests'] as List).single as Map)['title'],
          marker);
      expect((restoredOtherDevice['user'] as Map)['email'], email);

      // 5) Classement, recherche, profil et statut (stats publiques en clair).
      final board = await ServerService.getLeaderboard();
      expect(board, isNotNull, reason: 'leaderboard\n$serverLog');
      final mine = board!.firstWhere((e) => e['username'] == username);
      expect(mine['xp'], 450);
      expect(mine['level'], 3);
      expect(mine['rank'], isA<int>());
      final search =
          await ServerService.searchLeaderboard(username.toUpperCase());
      expect(search, isNotNull);
      expect(search!.any((e) => e['username'] == username), isTrue);
      final profile = await ServerService.getUserProfile('${mine['user_id']}');
      expect(profile, isNotNull);
      expect(profile!['username'], username);
      expect(profile['xp'], 450);
      final status = await ServerService.getSyncStatus();
      expect(status, isNotNull);
      expect(status!['linked'], isTrue);
      expect(status['username'], username);

      // 6) Export RGPD puis suppression effective dans SQLite.
      final exported = await ServerService.exportUserData();
      expect(exported, isNotNull, reason: 'export\n$serverLog');
      expect((exported!['account'] as Map)['username'], username);
      expect((exported['account'] as Map)['email'], email);
      expect((exported['game_progress'] as Map)['xp'], 450);
      expect((exported['encrypted_sync_data'] as Map)['has_encrypted_data'],
          isTrue);

      final deleted = await ServerService.deleteUserData(password: password);
      expect(deleted, isNotNull, reason: 'delete-data\n$serverLog');
      expect(deleted!['message'], isNotNull);

      final dumpAfter = await Process.run(
        serverPython,
        ['-c', _sqliteDumpScript, dbPath, email],
      );
      expect(dumpAfter.exitCode, 0, reason: 'sqlite: ${dumpAfter.stderr}');
      expect(jsonDecode((dumpAfter.stdout as String).trim()), isNull);
      expect(await ServerService.exportUserData(), isNull);
    });
  }, skip: liveSkipReason);
}
