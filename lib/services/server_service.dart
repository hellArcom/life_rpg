import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:http/http.dart' as http;
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:pointycastle/key_derivators/api.dart' as pc_kd_api;
import 'package:pointycastle/key_derivators/pbkdf2.dart' as pc_pbkdf2;
import 'package:pointycastle/digests/sha256.dart' as pc_digest;
import 'package:pointycastle/macs/hmac.dart' as pc_hmac;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/offline_manager.dart';
import '../models/game_models.dart';

/// Client HTTP silencieux vers le serveur Life RPG.
///
/// Toute erreur (hors-ligne, timeout, code != 2xx) renvoie `null` sans lever
/// d'exception : l'app ne doit JAMAIS afficher de message quand le serveur est
/// injoignable.
class ServerService {
  ServerService._();

  /// En debug : serveur local joignable via `adb reverse tcp:5000 tcp:5000`.
  /// En release : serveur de production (surchargeable via --dart-define=SERVER_URL=...).
  static const String _prodUrl = String.fromEnvironment(
    'SERVER_URL',
    defaultValue: 'https://liferpg.dpdns.org',
  );
  static const String _devUrl = 'https://liferpg.dpdns.org';
  static String get baseUrl => kDebugMode ? _devUrl : _prodUrl;
  static const Duration _timeout = Duration(seconds: 8);

  static String? _deviceId;
  static bool? _registered;
  static const _secureStorage = FlutterSecureStorage();
  static const _passwordKey = 'user_password';
  static const _guildKeysPrefix = 'guild_key_';

  /// HTTP client used for all requests. Overridable in tests (e.g. with a
  /// MockClient) so the network layer can be verified without a live server.
  static http.Client httpClient = http.Client();

  static const _deviceIdKey = 'device_id_secure';
  static Future<String>? _deviceIdFuture;

  /// Identifiant unique d'installation (32 hex). Créé une fois, persisté.
  /// Stocké à la fois en SecureStorage (prioritaire, chiffré) et Hive (compat).
  /// Un seul chargement à la fois : deux appels concurrents au premier
  /// lancement ne peuvent pas générer deux identifiants différents.
  static Future<String> ensureDeviceId() {
    if (_deviceId != null) return Future.value(_deviceId!);
    return _deviceIdFuture ??= _loadOrCreateDeviceId();
  }

  static Future<String> _loadOrCreateDeviceId() async {
    try {
      // Try SecureStorage first (chiffré)
      try {
        final secure = await _secureStorage.read(key: _deviceIdKey);
        if (secure != null && secure.isNotEmpty && RegExp(r'^[0-9a-f]{32}$').hasMatch(secure)) {
          _deviceId = secure;
          // Sync to Hive for legacy readers (seulement si nécessaire).
          if (OfflineManager.getData('device_id') != _deviceId) {
            await OfflineManager.saveData('device_id', _deviceId!);
          }
          return _deviceId!;
        }
      } catch (_) {}
      final saved = OfflineManager.getData('device_id');
      if (saved is String && saved.isNotEmpty && RegExp(r'^[0-9a-f]{32}$').hasMatch(saved)) {
        _deviceId = saved;
        try { await _secureStorage.write(key: _deviceIdKey, value: _deviceId!); } catch (_) {}
      } else {
        final rnd = Random.secure();
        _deviceId = List.generate(32, (_) => rnd.nextInt(16).toRadixString(16)).join();
        await OfflineManager.saveData('device_id', _deviceId!);
        try { await _secureStorage.write(key: _deviceIdKey, value: _deviceId!); } catch (_) {}
      }
      return _deviceId!;
    } finally {
      _deviceIdFuture = null;
    }
  }

  /// Dérive une clé AES-256 à partir du mot de passe utilisateur via PBKDF2-SHA256.
  /// Le sel est généré aléatoirement côté serveur (600k itérations OWASP 2024).
  /// Fonction synchrone : toujours appelée dans un isolat (compute), jamais
  /// sur le fil d'affichage.
  static Uint8List _deriveKeySync(List<String> args) {
    final derivator = pc_pbkdf2.PBKDF2KeyDerivator(pc_hmac.HMac(pc_digest.SHA256Digest(), 64))
      ..init(pc_kd_api.Pbkdf2Parameters(Uint8List.fromList(args[1].codeUnits), 600000, 32));
    return derivator.process(Uint8List.fromList(args[0].codeUnits));
  }

  /// PBKDF2 + AES-GCM + base64 dans un isolat : le calcul lourd ne bloque pas
  /// l'interface. Un gros état de jeu (plusieurs Mo) gelait le fil principal
  /// pendant plusieurs secondes, ce qui déclenchait « Life RPG ne répond pas »
  /// (ANR Android) quand la synchronisation serveur était activée.
  static Map<String, String> _encryptSyncIsolate(List<String> args) {
    final password = args[0];
    final salt = args[1];
    final plaintext = args[2];
    final key = encrypt.Key(_deriveKeySync([password, salt]));
    final iv = encrypt.IV.fromSecureRandom(12);
    final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: encrypt.AESMode.gcm));
    final encrypted = encrypter.encrypt(plaintext, iv: iv);
    return {
      'data': base64Encode(encrypted.bytes),
      'iv': base64Encode(iv.bytes),
      'salt': salt,
    };
  }

  /// PBKDF2 + AES-GCM + JSON dans un isolat. Retourne les données claires ou
  /// null en cas d'échec (mauvaise clé, blob abîmé, AAD invalide).
  static Map<String, dynamic>? _decryptSyncIsolate(List<String> args) {
    try {
      final password = args[0];
      final salt = args[1];
      final key = encrypt.Key(_deriveKeySync([password, salt]));
      final iv = encrypt.IV(base64Decode(args[2]));
      final encrypter = encrypt.Encrypter(encrypt.AES(key, mode: encrypt.AESMode.gcm));
      final decrypted = encrypter.decrypt(
          encrypt.Encrypted(base64Decode(args[3])), iv: iv);
      final decoded = jsonDecode(decrypted) as Map<String, dynamic>;
      // Vérification de l'AAD. Le blob peut avoir été chiffré sur un autre
      // appareil du même compte (réinstallation, changement de téléphone) :
      // on contrôle le format, pas l'identifiant de l'appareil qui a chiffré.
      final aad = decoded['aad'] as String?;
      if (aad != null && !RegExp(r'^user:[0-9a-f]{32}:ts:\d+$').hasMatch(aad)) {
        return null;
      }
      return decoded['data'] as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Chiffre les données de sync avec la clé dérivée du mot de passe.
  /// Retourne un Map avec les données chiffrées (base64), l'IV (base64) et le sel (base64).
  static Future<Map<String, String>> _encryptSyncData(Map<String, dynamic> data, String password, {String? salt}) async {
    final saltBytes = salt != null ? base64Decode(salt) : _generateRandomSalt();
    final finalSalt = base64Encode(saltBytes);
    // Enveloppe JSON construite ici ; PBKDF2 + AES-GCM + base64 dans l'isolat.
    final deviceId = _deviceId ?? 'unknown';
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final plaintext = jsonEncode({
      'data': data,
      'aad': 'user:$deviceId:ts:$timestamp',
    });
    return compute(_encryptSyncIsolate, <String>[password, finalSalt, plaintext]);
  }

  /// Déchiffre les données de sync avec la clé dérivée du mot de passe.
  static Future<Map<String, dynamic>?> _decryptSyncData(Map<String, dynamic> encData, String password) async {
    try {
      final salt = encData['salt'] as String? ?? '';
      final iv = encData['iv'];
      final raw = encData['data'];
      if (iv is! String || raw is! String) return null;
      final data = await compute(
          _decryptSyncIsolate, <String>[password, salt, iv, raw]);
      if (data == null) {
        debugPrint('ServerService: _decryptSyncData failed');
      }
      return data;
    } catch (e) {
      debugPrint('ServerService: _decryptSyncData failed: $e');
      return null;
    }
  }

  static Uint8List _generateRandomSalt() {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
  }

  static Future<bool> isRegistered() async {
    _registered ??= OfflineManager.getData('server_registered') == true;
    return _registered!;
  }

  /// Oublie l'état d'inscription en cache après une suppression de compte.
  static void resetRegistrationCache() {
    _registered = false;
  }

  /// Sauvegarde le mot de passe utilisateur dans le stockage sécurisé.
  /// Appelé après linkAccount/registerAccount réussis.
  static Future<void> saveUserPassword(String password) async {
    await _secureStorage.write(key: _passwordKey, value: password);
  }

  /// Récupère le mot de passe utilisateur depuis le stockage sécurisé.
  /// Retourne null si pas de mot de passe stocké.
  static Future<String?> getUserPassword() async {
    return await _secureStorage.read(key: _passwordKey);
  }

  /// Efface le mot de passe utilisateur (appelé au unlink).
  static Future<void> clearUserPassword() async {
    await _secureStorage.delete(key: _passwordKey);
  }

  /// Sauvegarde la clé de chiffrement d'une guilde dans le stockage sécurisé.
  static Future<void> saveGuildEncryptionKey(String guildId, String key) async {
    await _secureStorage.write(key: '$_guildKeysPrefix$guildId', value: key);
  }

  /// Récupère la clé de chiffrement d'une guilde depuis le stockage sécurisé.
  static Future<String?> getGuildEncryptionKey(String guildId) async {
    return await _secureStorage.read(key: '$_guildKeysPrefix$guildId');
  }

  /// Sauvegarde la clé courante et les anciennes clés nécessaires à l'historique.
  static Future<void> saveGuildEncryptionKeys(String guildId, List<String> keys) async {
    final validKeys = keys.where((key) => RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(key)).toSet();
    if (validKeys.isEmpty) return;
    await _secureStorage.write(
      key: '$_guildKeysPrefix$guildId',
      value: jsonEncode(validKeys.toList()),
    );
  }

  /// Retourne les clés courante et précédentes, en acceptant l'ancien stockage simple.
  static Future<List<String>> getGuildEncryptionKeys(String guildId) async {
    final stored = await _secureStorage.read(key: '$_guildKeysPrefix$guildId');
    if (stored == null || stored.isEmpty) return [];
    try {
      final decoded = jsonDecode(stored);
      if (decoded is List) {
        return decoded.whereType<String>()
            .where((key) => RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(key))
            .toList();
      }
    } on FormatException {
      if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(stored)) return [stored];
    }
    return [];
  }

  /// Efface la clé de chiffrement d'une guilde (appelé au leave/kick).
  static Future<void> clearGuildEncryptionKey(String guildId) async {
    await _secureStorage.delete(key: '$_guildKeysPrefix$guildId');
  }

  static Future<Map<String, dynamic>?> _post(String path, Map<String, dynamic> body,
      {Duration? timeout}) async {
    try {
      final deviceId = await ensureDeviceId();
      final resp = await httpClient
          .post(
            Uri.parse('$baseUrl$path'),
            headers: {
              'Content-Type': 'application/json',
              'X-Device-ID': deviceId,
            },
            body: jsonEncode(body),
          )
          .timeout(timeout ?? _timeout);
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        return jsonDecode(resp.body) as Map<String, dynamic>;
      }
      // Le corps peut contenir des données de compte : on ne garde que le code.
      debugPrint('ServerService POST $path ${resp.statusCode}');
      return null;
    } catch (e) {
      debugPrint('ServerService POST $path : $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _get(String path) async {
    try {
      final deviceId = await ensureDeviceId();
      final resp = await httpClient.get(
        Uri.parse('$baseUrl$path'),
        headers: {'X-Device-ID': deviceId},
      ).timeout(_timeout);
      if (resp.statusCode == 200) {
        return jsonDecode(resp.body) as Map<String, dynamic>;
      }
      debugPrint('ServerService GET $path ${resp.statusCode}');
    } catch (e) {
      debugPrint('ServerService GET $path : $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _delete(String path) async {
    try {
      final deviceId = await ensureDeviceId();
      final resp = await httpClient.delete(
        Uri.parse('$baseUrl$path'),
        headers: {
          'Content-Type': 'application/json',
          'X-Device-ID': deviceId,
        },
      ).timeout(_timeout);
      if (resp.statusCode == 200 || resp.statusCode == 201 || resp.statusCode == 204) {
        if (resp.body.isEmpty) return {'ok': true};
        return jsonDecode(resp.body) as Map<String, dynamic>;
      }
      debugPrint('ServerService DELETE $path ${resp.statusCode}: ${resp.body}');
      return {'error': jsonDecode(resp.body)};
    } catch (e) {
      debugPrint('ServerService DELETE $path : $e');
    }
    return null;
  }

  /// Enregistre l'installation (idempotent côté serveur).
  static Future<Map<String, dynamic>?> register(String referralCode) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'platform': _platform(),
      'app_version': await _appVersion(),
      if (referralCode.isNotEmpty) 'referral_code': referralCode,
    };
    final res = await _post('/api/v1/register', body);
    if (res != null && res['error'] == null) {
      _registered = true;
      await OfflineManager.saveData('server_registered', true);
    }
    return res;
  }

  /// Signal de lancement : active le comptage utilisateurs + reçoit les
  /// récompenses de parrainage en attente.
  static Future<Map<String, dynamic>?> ping() async {
    return _post('/api/v1/ping', <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'app_version': await _appVersion(),
      'platform': _platform(),
    });
  }

  /// Soumet le code de parrainage saisi par l'utilisateur.
  static Future<Map<String, dynamic>?> submitReferral(String code) async {
    return _post('/api/v1/referral/submit', <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'code': code,
    });
  }

  /// Récupère les infos de mise à jour depuis le serveur.
  static Future<Map<String, dynamic>?> fetchUpdate() => _get('/api/v1/update');

  // ====== GUILDES ======

  /// Liste toutes les guildes publiques
  static Future<List<Map<String, dynamic>>?> getGuilds() async {
    final res = await _get('/api/v1/guilds');
    if (res != null && res['guilds'] is List) {
      return (res['guilds'] as List).cast<Map<String, dynamic>>();
    }
    return null;
  }

  /// Détail d'une guilde
  static Future<Map<String, dynamic>?> getGuildDetail(String guildId) async {
    return _get('/api/v1/guilds/$guildId');
  }

  /// Crée une guilde
  static Future<Map<String, dynamic>?> createGuild({
    required String name,
    required String description,
    required GuildJoinType joinType,
    required int minLevel,
    required int maxMembers,
    String? logoUrl,
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'description': description,
      'join_type': joinType.name,
      'min_level': minLevel,
      'max_members': maxMembers,
      if (logoUrl != null) 'logo_url': logoUrl,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/create', body);
  }

  /// Rejoint une guilde
  static Future<Map<String, dynamic>?> joinGuild(String guildId) async {
    final body = <String, dynamic>{
      'guild_id': guildId,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/join', body);
  }

  /// Quitte une guilde
  static Future<Map<String, dynamic>?> leaveGuild(String guildId, {bool showLog = true}) async {
    final body = <String, dynamic>{
      'guild_id': guildId,
      'show_log': showLog,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/leave', body);
  }

  /// Exclut un membre
  static Future<Map<String, dynamic>?> kickMember(String guildId, String targetUid) async {
    final body = <String, dynamic>{
      'target_id': targetUid,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/kick', body);
  }

  /// Promouvoir un membre en sous-chef
  static Future<Map<String, dynamic>?> promoteMember(String guildId, String targetUid) async {
    final body = <String, dynamic>{
      'target_id': targetUid,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/promote', body);
  }

  /// Rétrograder un sous-chef en membre
  static Future<Map<String, dynamic>?> demoteMember(String guildId, String targetUid) async {
    final body = <String, dynamic>{
      'target_id': targetUid,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/demote', body);
  }

  /// Transférer la direction de la guilde
  static Future<Map<String, dynamic>?> transferOwnership(String guildId, String targetUid) async {
    final body = <String, dynamic>{
      'target_id': targetUid,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/transfer', body);
  }

  /// Mettre à jour les paramètres de la guilde
  static Future<Map<String, dynamic>?> updateGuild(String guildId, {
    String? name,
    String? description,
    String? logoUrl,
    GuildJoinType? joinType,
    int? minLevel,
    int? maxMembers,
  }) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
    };
    if (name != null) body['name'] = name;
    if (description != null) body['description'] = description;
    if (logoUrl != null) body['logo_url'] = logoUrl;
    if (joinType != null) body['join_type'] = joinType.name;
    if (minLevel != null) body['min_level'] = minLevel;
    if (maxMembers != null) body['max_members'] = maxMembers;
    return _post('/api/v1/guilds/$guildId/update', body);
  }

  /// Invite un utilisateur dans la guilde
  static Future<Map<String, dynamic>?> inviteToGuild(String guildId, String username) async {
    final body = <String, dynamic>{
      'username': username,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/invite', body);
  }

  /// Mes guildes
  static Future<List<Map<String, dynamic>>?> getMyGuilds() async {
    final res = await _get('/api/v1/user/guilds');
    if (res != null && res['guilds'] is List) {
      return (res['guilds'] as List).cast<Map<String, dynamic>>();
    }
    return null;
  }

  /// Détail de ma guilde (avec membres)
  static Future<Map<String, dynamic>?> getGuildMembers(String guildId) async {
    return _get('/api/v1/guilds/$guildId/members');
  }

  /// Logs de guilde
  static Future<List<Map<String, dynamic>>?> getGuildLogs(String guildId, {int page = 1}) async {
    final res = await _get('/api/v1/guilds/$guildId/logs?page=$page');
    if (res != null && res['logs'] is List) {
      return (res['logs'] as List).cast<Map<String, dynamic>>();
    }
    return null;
  }

  /// Clé de chiffrement du chat guilde
  static Future<Map<String, dynamic>?> getGuildChatKey(String guildId) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/key', body);
  }

  /// Quêtes de guilde
  static Future<List<Map<String, dynamic>>?> getGuildQuests(String guildId) async {
    final res = await _get('/api/v1/guilds/$guildId/quests');
    if (res != null && res['quests'] is List) {
      return (res['quests'] as List).cast<Map<String, dynamic>>();
    }
    return null;
  }

  /// Créer une quête de guilde
  static Future<Map<String, dynamic>?> createGuildQuest(String guildId, String title, String description, int xpReward, int coinReward) async {
    final body = <String, dynamic>{
      'title': title,
      'description': description,
      'xp_reward': xpReward,
      'coin_reward': coinReward,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/quests', body);
  }

  /// Compléter une quête de guilde
  static Future<Map<String, dynamic>?> completeGuildQuest(String guildId, String questId) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/guilds/$guildId/quests/$questId/complete', body);
  }

  /// Annuler une quête de guilde
  static Future<Map<String, dynamic>?> deleteGuildQuest(String guildId, String questId) async {
    return _delete('/api/v1/guilds/$guildId/quests/$questId');
  }

  /// Classement des guildes
  static Future<List<Map<String, dynamic>>?> getGuildLeaderboard() async {
    final res = await _get('/api/v1/guilds/leaderboard');
    if (res != null && res['leaderboard'] is List) {
      return (res['leaderboard'] as List).cast<Map<String, dynamic>>();
    }
    return null;
  }

  /// Mes invitations
  static Future<List<Map<String, dynamic>>?> getMyInvitations() async {
    final res = await _get('/api/v1/user/invitations');
    if (res != null && res['invitations'] is List) {
      return (res['invitations'] as List).cast<Map<String, dynamic>>();
    }
    return null;
  }

  /// Répond à une invitation
  static Future<Map<String, dynamic>?> respondToInvitation(String invitationId, bool accept) async {
    final body = <String, dynamic>{
      'accept': accept,
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/invitations/$invitationId/respond', body);
  }

  /// Profil utilisateur par ID
  static Future<Map<String, dynamic>?> getUserProfile(String uid) async {
    return _get('/api/v1/users/$uid/profile');
  }

  /// Profil utilisateur par pseudo (recherche serveur puis profil).
  static Future<Map<String, dynamic>?> getUserProfileByPseudo(String pseudo) async {
    // searchLeaderboard retombe déjà sur /leaderboard si /search est absent.
    final matches = await searchLeaderboard(pseudo);
    if (matches == null) return null;
    final normalized = pseudo.trim().toLowerCase();
    final user = matches
        .where((u) =>
            (u['username'] ?? u['pseudo'] ?? '').toString().toLowerCase() ==
            normalized)
        .firstOrNull;
    if (user == null || user['user_id'] == null) return null;
    return getUserProfile(user['user_id'].toString());
  }

  /// Health check - ping le serveur pour vérifier la connectivité
  static Future<Map<String, dynamic>?> healthCheck() async {
    try {
      final deviceId = await ensureDeviceId();
      final url = '$baseUrl/api/v1/ping';
      debugPrint('ServerService healthCheck: POST $url');
      final resp = await httpClient
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'X-Device-ID': deviceId,
            },
            body: jsonEncode({'device_id': deviceId}),
          )
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        return jsonDecode(resp.body) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('ServerService healthCheck error: $e');
    }
    return null;
  }

  // ====== ACCOUNT LINKING & SYNC ======

  /// Lie le device à un compte existant (email + password)
  static Future<Map<String, dynamic>?> linkAccount({
    required String email,
    required String password,
  }) async {
    final body = <String, dynamic>{
      'email': email,
      'password': password,
      'device_id': await ensureDeviceId(),
    };
    final res = await _post('/api/v1/account/link', body);
    if (res != null && res['message'] != null) {
      await saveUserPassword(password);
    }
    return res;
  }

  /// Crée un nouveau compte et le lie au device
  static Future<Map<String, dynamic>?> registerAccount({
    required String email,
    required String username,
    required String password,
  }) async {
    final body = <String, dynamic>{
      'email': email,
      'username': username,
      'password': password,
      'device_id': await ensureDeviceId(),
    };
    final res = await _post('/api/v1/account/register', body);
    if (res != null && res['message'] != null) {
      await saveUserPassword(password);
    }
    return res;
  }

  /// Délie le device du compte — requiert le mot de passe stocké pour prouver la propriété
  static Future<Map<String, dynamic>?> unlinkAccount({String? passwordOverride}) async {
    final pwd = passwordOverride ?? await getUserPassword();
    if (pwd == null || pwd.isEmpty) {
      debugPrint('ServerService unlinkAccount: no password stored, unlink requires password');
      return null;
    }
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'password': pwd,
    };
    final res = await _post('/api/v1/account/unlink', body);
    if (res != null && res['message'] != null) {
      await clearUserPassword();
    }
    return res;
  }

  /// Synchronise les données locale → serveur → retourne l'état serveur
  /// [mode] : 'merge' (défaut, somme), 'push' (local→serveur), 'pull' (serveur→local)
  /// [password] : si fourni, chiffre les données côté client avant envoi (E2E)
  /// [timeout] : délai maximal (60 s par défaut pour les gros blobs chiffrés).
  static Future<Map<String, dynamic>?> syncData(Map<String, dynamic> localData,
      {String mode = 'merge', String? password, Duration? timeout}) async {
    final deviceId = await ensureDeviceId();
    final body = <String, dynamic>{
      'device_id': deviceId,
      'mode': mode,
    };
    
    if (password != null && password.isNotEmpty) {
      if (mode == 'pull') {
        // En pull, le serveur renvoie simplement le blob stocké : inutile de
        // chiffrer une copie locale (cela évite une dérivation PBKDF2 en plus).
        body['encrypted'] = true;
      } else {
        // Chiffrement côté client avec clé dérivée du mot de passe + salt aléatoire
        final enc = await _encryptSyncData(localData, password);
        body['data'] = enc['data'];
        body['iv'] = enc['iv'];
        body['salt'] = enc['salt'];
        body['encrypted'] = true;
        // Le serveur ne peut pas déchiffrer le blob : on transmet en clair les
        // seuls champs affichés dans les classements (XP, niveau...), pour que
        // les classements restent à jour même avec le chiffrement E2E.
        // Seuls les champs publics (classements) sortent en clair, jamais le reste.
        body['stats'] = {
          for (final k in const ['level', 'globalXp', 'coins', 'streak', 'badgeIds', 'total_quests_completed'])
            if (localData.containsKey(k)) k: localData[k],
        };
      }
    } else {
      body['data'] = localData;
    }
    
    return _post('/api/v1/account/sync', body,
        timeout: timeout ?? const Duration(seconds: 60));
  }

  /// Envoie uniquement les statistiques de classement (sans la sauvegarde).
  /// Appelé à chaque changement d'XP/niveau pour que les classements soient
  /// à jour en continu et pas seulement au lancement de l'app.
  /// Mode 'push' : l'app a déjà fusionné le serveur (loadLeaderboard /
  /// syncWithServer) avant d'envoyer, donc une baisse d'XP (pénalité) doit
  /// être reflétée. En 'merge' le serveur garderait l'ancien maximum.
  static Future<Map<String, dynamic>?> pushStats(Map<String, dynamic> stats) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'mode': 'push',
      'stats': stats,
    };
    return _post('/api/v1/account/sync', body);
  }

  /// Déchiffre la réponse de sync si elle est chiffrée
  static Future<Map<String, dynamic>?> decryptSyncResponse(Map<String, dynamic> response, String password) async {
    if (response['encrypted'] == true) {
      final data = response['data'];
      final iv = response['iv'];
      final salt = response['salt'];
      if (data is String && iv is String && salt is String) {
        return _decryptSyncData({'data': data, 'iv': iv, 'salt': salt}, password);
      }
      // Réponse chiffrée incomplète ou abîmée : on ignore sans planter.
      return null;
    }
    // Réponse non chiffrée (ancien format ou mode sans mot de passe)
    final data = response['data'];
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  /// Vérifie le statut de sync
  static Future<Map<String, dynamic>?> getSyncStatus() async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
    };
    return _post('/api/v1/account/sync/status', body);
  }

  /// Récupère le classement mondial complet des joueurs (tous les rangs).
  static Future<List<Map<String, dynamic>>?> getLeaderboard() async {
    final res = await _get('/api/v1/leaderboard');
    if (res != null && res['leaderboard'] is List) {
      return (res['leaderboard'] as List).cast<Map<String, dynamic>>();
    }
    return null;
  }

  /// Recherche un joueur par pseudo et renvoie les résultats avec leur rang
  /// mondial. Si le serveur ne connaît pas `/leaderboard/search` (ancien
  /// serveur), la recherche se fait dans la liste de `/leaderboard`.
  /// Renvoie `null` si le serveur est injoignable.
  static Future<List<Map<String, dynamic>>?> searchLeaderboard(
      String query) async {
    final q = query.trim();
    if (q.isEmpty) return <Map<String, dynamic>>[];
    final res =
        await _get('/api/v1/leaderboard/search?q=${Uri.encodeQueryComponent(q)}');
    if (res != null && res['results'] is List) {
      return (res['results'] as List).cast<Map<String, dynamic>>();
    }
    // Serveur plus ancien sans /leaderboard/search : filtrage local de la
    // liste renvoyée par /leaderboard (le rang est recalculé s'il manque).
    final all = await getLeaderboard();
    if (all == null) return null;
    final lower = _foldSearch(q);
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < all.length; i++) {
      final row = Map<String, dynamic>.from(all[i]);
      final name =
          _foldSearch((row['username'] ?? row['pseudo'] ?? '').toString());
      if (name.contains(lower)) {
        row['rank'] ??= i + 1;
        row['user_id'] ??= row['id'];
        out.add(row);
      }
    }
    return out;
  }

  /// Minuscules sans accents pour la recherche locale (repli ancien serveur).
  static String _foldSearch(String value) {
    const accents = {
      'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'å': 'a',
      'ç': 'c', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n',
      'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
      'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y',
      'œ': 'oe', 'æ': 'ae',
    };
    final buffer = StringBuffer();
    for (final rune in value.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      buffer.write(accents[ch] ?? ch);
    }
    return buffer.toString();
  }

  static String _platform() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.linux:
        return 'linux';
      case TargetPlatform.macOS:
        return 'macos';
      default:
        return kIsWeb ? 'web' : 'unknown';
    }
  }

  static Future<String> _appVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return info.version;
    } catch (_) {
      return '0.0.0';
    }
  }

  // ====== RGPD / GESTION DU COMPTE ======

  /// Change le mot de passe de l'utilisateur (RGPD - droit de rectification).
  static Future<Map<String, dynamic>?> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'current_password': currentPassword,
      'new_password': newPassword,
    };
    return _post('/api/v1/account/update-password', body);
  }

  /// Change l'adresse email de l'utilisateur (RGPD - droit de rectification).
  static Future<Map<String, dynamic>?> updateEmail({
    required String password,
    required String newEmail,
  }) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'password': password,
      'new_email': newEmail,
    };
    return _post('/api/v1/account/update-email', body);
  }

  /// Change le pseudo de l'utilisateur (RGPD - droit de rectification).
  static Future<Map<String, dynamic>?> updateUsername({
    required String password,
    required String newUsername,
  }) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'password': password,
      'new_username': newUsername,
    };
    return _post('/api/v1/account/update-username', body);
  }

  /// Exporte toutes les données utilisateur depuis le serveur (RGPD - droit à la portabilité).
  static Future<Map<String, dynamic>?> exportUserData() async {
    return _get('/api/v1/account/export');
  }

  /// Supprime toutes les données utilisateur du serveur (RGPD - droit à l'effacement).
  static Future<Map<String, dynamic>?> deleteUserData({
    required String password,
  }) async {
    final body = <String, dynamic>{
      'device_id': await ensureDeviceId(),
      'password': password,
    };
    return _post('/api/v1/account/delete-data', body);
  }

  /// Récupère les documents légaux (CGU, Politique de Confidentialité).
  static Future<Map<String, dynamic>?> fetchLegalDocuments() async {
    return _get('/api/v1/legal');
  }
}