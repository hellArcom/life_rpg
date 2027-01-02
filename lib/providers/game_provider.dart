import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../models/game_models.dart';
import '../services/audio_service.dart';
import '../services/notification_service.dart';
import '../services/server_service.dart';
import '../services/chat_service.dart';
import '../services/widget_service.dart';
import '../services/auto_verify_service.dart';
import '../core/auto_verify.dart';
import '../core/offline_manager.dart';
import '../core/data_migration.dart';
import '../core/utils.dart';
import '../core/progression.dart';
import '../core/translations.dart';
import 'settings_provider.dart';

Object _unset = Object();

/// XP nécessaire pour atteindre [level]. Courbe adoucie après 50 pour éviter le mur à 100+.
int xpForLevel(int level) {
  if (level <= 1) return 0;
  if (level <= 50) return pow(level - 1, 2).toInt() * 100;
  const base = 240100; // xp for 50
  final extra = level - 50;
  // 7000 linéaire + 40 quadratique doux
  return base + extra * 7000 + pow(extra, 2).toInt() * 40;
}

/// Fusionne le catalogue sauvegardé avec les articles par défaut : les
/// nouveaux articles sont ajoutés, les articles existants et personnalisés
/// sont conservés, et l'ordre des articles par défaut est respecté.
List<ShopItem> mergeDefaultShopItems(
    List<ShopItem> saved, List<ShopItem> defaults) {
  final byId = {for (final item in saved) item.id: item};
  return <ShopItem>[
    for (final item in defaults) byId.remove(item.id) ?? item,
    ...byId.values,
  ];
}

/// Niveau déduit de l'XP totale (recherche linéaire, <1000 itérations max).
int calculateLevelFromXp(int xp) {
  if (xp < 0) return 1;
  int lvl = 1;
  // Avance rapide par paliers
  while (xp >= xpForLevel(lvl + 1)) {
    lvl++;
    if (lvl > 999) break;
  }
  return lvl;
}

/// Bonus d'XP selon le niveau : +1.66% par niveau, cap 2.5x (niv 90+).
double levelBonusFactor(int level) {
  return (1.0 + level / 60.0).clamp(1.0, 3.0);
}

ChatMessage _chatMessageFromSocket(Map<String, dynamic> data, String guildId) {
  DateTime ts;
  final raw = data['timestamp']?.toString();
  if (raw != null && RegExp(r'^\d{1,2}:\d{2}$').hasMatch(raw)) {
    final parts = raw.split(':');
    final now = DateTime.now();
    ts = DateTime(
        now.year, now.month, now.day, int.parse(parts[0]), int.parse(parts[1]));
  } else {
    ts = (raw != null ? DateTime.tryParse(raw) : null) ?? DateTime.now();
  }
  return ChatMessage(
    id: data['id']?.toString() ??
        DateTime.now().millisecondsSinceEpoch.toString(),
    senderId: data['sender_id']?.toString() ?? '',
    senderName: data['sender_name'] as String? ?? '?',
    text: data['content'] as String? ?? '',
    timestamp: ts,
    room: data['room'] as String? ?? 'guild_$guildId',
    deleted: data['deleted'] as bool? ?? false,
  );
}

class GameState {
  final UserProfile user;
  final List<Skill> skills;
  final List<Quest> quests;
  final List<Reward> rewards;
  final List<SkillCategory> categories;
  final List<Bet> bets;
  final List<GameBadge> availableBadges;
  final Guild? currentGuild;
  final List<Guild> availableGuilds;
  final List<Guild> myGuilds;
  final List<Guild> guildLeaderboard;
  final List<GuildMember> guildMembers;
  final List<GuildInvitation> guildInvitations;
  final List<GuildQuest> guildQuests;
  final List<GuildLog> guildLogs;
  final List<ChatMessage> guildMessages;
  final List<LeaderboardEntry> leaderboard;
  final List<ShopItem> shopItems;
  final List<LootBox> lootBoxes;
  final int lootBoxProgress;

  /// Quêtes terminées depuis le début de la semaine (coffre hebdomadaire).
  final int weeklyChestProgress;

  /// Lundi 00:00 de la semaine du coffre en cours.
  final DateTime? weeklyChestWeekStart;

  /// Coffre hebdomadaire déjà ouvert cette semaine.
  final bool weeklyChestClaimed;
  final List<int> weeklyXpLog;
  final DateTime? lastWeeklyLogWeekStart;
  final DateTime? lastPenaltyDate;
  final bool celebrationPending;
  final List<EveningEntry> eveningLog;
  final int dataVersion;
  final bool isAccountLinked;
  final bool guildOffline;
  final Map<String, String> guildEncryptionKeys;

  GameState({
    required this.user,
    required this.skills,
    required this.quests,
    required this.rewards,
    required this.categories,
    required this.bets,
    required this.availableBadges,
    currentGuild,
    this.availableGuilds = const [],
    this.myGuilds = const [],
    this.guildMembers = const [],
    this.guildInvitations = const [],
    this.guildQuests = const [],
    this.guildLogs = const [],
    this.guildMessages = const [],
    this.leaderboard = const [],
    this.shopItems = const [],
    this.lootBoxes = const [],
    this.lootBoxProgress = 0,
    this.weeklyChestProgress = 0,
    this.weeklyChestWeekStart,
    this.weeklyChestClaimed = false,
    this.weeklyXpLog = const [],
    this.lastWeeklyLogWeekStart,
    this.lastPenaltyDate,
    this.celebrationPending = false,
    this.eveningLog = const [],
    this.guildLeaderboard = const [],
    this.dataVersion = 0,
    this.isAccountLinked = false,
    this.guildOffline = false,
    this.guildEncryptionKeys = const {},
  }) : currentGuild = currentGuild;

  /// Étapes d'un objectif, dans l'ordre du journal.
  List<Quest> stepsOf(String goalId) =>
      quests.where((q) => q.parentId == goalId).toList();

  /// Vrai si [questId] contient au moins une étape : c'est un objectif.
  bool isGoal(String questId) => quests.any((q) => q.parentId == questId);

  /// Nombre d'étapes terminées de cet objectif.
  int doneStepsOf(String goalId) => quests
      .where((q) => q.parentId == goalId && q.status == QuestStatus.completed)
      .length;

  GameState copyWith({
    UserProfile? user,
    List<Skill>? skills,
    List<Quest>? quests,
    List<Reward>? rewards,
    List<SkillCategory>? categories,
    List<Bet>? bets,
    List<GameBadge>? availableBadges,
    Guild? currentGuild,
    bool? clearCurrentGuild,
    List<Guild>? availableGuilds,
    List<Guild>? myGuilds,
    List<Guild>? guildLeaderboard,
    List<GuildMember>? guildMembers,
    List<GuildInvitation>? guildInvitations,
    List<GuildQuest>? guildQuests,
    List<GuildLog>? guildLogs,
    List<ChatMessage>? guildMessages,
    List<LeaderboardEntry>? leaderboard,
    List<ShopItem>? shopItems,
    List<LootBox>? lootBoxes,
    int? lootBoxProgress,
    int? weeklyChestProgress,
    DateTime? weeklyChestWeekStart,
    bool? weeklyChestClaimed,
    List<int>? weeklyXpLog,
    DateTime? lastWeeklyLogWeekStart,
    DateTime? lastPenaltyDate,
    bool? celebrationPending,
    List<EveningEntry>? eveningLog,
    int? dataVersion,
    bool? isAccountLinked,
    bool? guildOffline,
    Map<String, String>? guildEncryptionKeys,
  }) {
    return GameState(
      user: user ?? this.user,
      skills: skills ?? this.skills,
      quests: quests ?? this.quests,
      rewards: rewards ?? this.rewards,
      categories: categories ?? this.categories,
      bets: bets ?? this.bets,
      availableBadges: availableBadges ?? this.availableBadges,
      currentGuild: clearCurrentGuild == true
          ? null
          : (currentGuild ??
              (this.currentGuild == _unset ? null : this.currentGuild)),
      availableGuilds: availableGuilds ?? this.availableGuilds,
      myGuilds: myGuilds ?? this.myGuilds,
      guildLeaderboard: guildLeaderboard ?? this.guildLeaderboard,
      guildMembers: guildMembers ?? this.guildMembers,
      guildInvitations: guildInvitations ?? this.guildInvitations,
      guildQuests: guildQuests ?? this.guildQuests,
      guildLogs: guildLogs ?? this.guildLogs,
      guildMessages: guildMessages ?? this.guildMessages,
      leaderboard: leaderboard ?? this.leaderboard,
      shopItems: shopItems ?? this.shopItems,
      lootBoxes: lootBoxes ?? this.lootBoxes,
      lootBoxProgress: lootBoxProgress ?? this.lootBoxProgress,
      weeklyChestProgress: weeklyChestProgress ?? this.weeklyChestProgress,
      weeklyChestWeekStart: weeklyChestWeekStart ?? this.weeklyChestWeekStart,
      weeklyChestClaimed: weeklyChestClaimed ?? this.weeklyChestClaimed,
      weeklyXpLog: weeklyXpLog ?? this.weeklyXpLog,
      lastWeeklyLogWeekStart:
          lastWeeklyLogWeekStart ?? this.lastWeeklyLogWeekStart,
      lastPenaltyDate: lastPenaltyDate ?? this.lastPenaltyDate,
      celebrationPending: celebrationPending ?? this.celebrationPending,
      eveningLog: eveningLog ?? this.eveningLog,
      dataVersion: dataVersion ?? this.dataVersion,
      isAccountLinked: isAccountLinked ?? this.isAccountLinked,
      guildOffline: guildOffline ?? this.guildOffline,
      guildEncryptionKeys: guildEncryptionKeys ?? this.guildEncryptionKeys,
    );
  }

  /// Vrai si l'état contient des listes uniquement fournies par le serveur
  /// (classement, chat, guildes disponibles…), qui ne sont pas persistées.
  bool get hasServerCaches =>
      leaderboard.isNotEmpty ||
      availableGuilds.isNotEmpty ||
      guildLeaderboard.isNotEmpty ||
      guildMembers.isNotEmpty ||
      guildInvitations.isNotEmpty ||
      guildQuests.isNotEmpty ||
      guildLogs.isNotEmpty ||
      guildMessages.isNotEmpty;

  /// Copie sans les listes venant du serveur (non sauvegardées).
  GameState withoutServerCaches() => copyWith(
        leaderboard: const [],
        availableGuilds: const [],
        guildLeaderboard: const [],
        guildMembers: const [],
        guildInvitations: const [],
        guildQuests: const [],
        guildLogs: const [],
        guildMessages: const [],
      );

  Map<String, dynamic> toJson() => {
        'user': user.toJson(),
        'skills': skills.map((s) => s.toJson()).toList(),
        'quests': quests.map((q) => q.toJson()).toList(),
        'rewards': rewards.map((r) => r.toJson()).toList(),
        'categories': categories.map((c) => c.toJson()).toList(),
        'bets': bets.map((b) => b.toJson()).toList(),
        'availableBadges': availableBadges.map((b) => b.toJson()).toList(),
        'shopItems': shopItems.map((s) => s.toJson()).toList(),
        'lootBoxes': lootBoxes.map((l) => l.toJson()).toList(),
        'lootBoxProgress': lootBoxProgress,
        'weeklyChestProgress': weeklyChestProgress,
        'weeklyChestWeekStart': weeklyChestWeekStart?.toIso8601String(),
        'weeklyChestClaimed': weeklyChestClaimed,
        'weeklyXpLog': weeklyXpLog,
        'lastWeeklyLogWeekStart': lastWeeklyLogWeekStart?.toIso8601String(),
        'lastPenaltyDate': lastPenaltyDate?.toIso8601String(),
        'celebrationPending': false,
        'eveningLog': eveningLog.map((e) => e.toJson()).toList(),
        'dataVersion': dataVersion,
        'isAccountLinked': isAccountLinked,
        'guildOffline': guildOffline,
        'currentGuild': currentGuild?.toJson(),
        'myGuilds': myGuilds.map((g) => g.toJson()).toList(),
        // Les listes venant du serveur (classement, guildes disponibles,
        // membres, journal, chat…) ne sont ni sauvegardées ni envoyées dans
        // la sauvegarde de compte : elles peuvent être volumineuses et sont
        // rechargées à l'ouverture de leur écran. Sans ça, chaque sauvegarde
        // et chaque synchronisation réécrivait plusieurs mégaoctets.
        // Les clés de chiffrement de guilde restent dans SecureStorage.
      };

  static List<T> _safeList<T>(dynamic raw, T Function(dynamic) parser) {
    if (raw is! List) return [];
    final out = <T>[];
    for (final e in raw) {
      try {
        out.add(parser(e));
      } catch (_) {}
    }
    return out;
  }

  static DateTime? _safeDate(dynamic raw) {
    if (raw is! String) return null;
    try {
      return DateTime.parse(raw);
    } catch (_) {
      return null;
    }
  }

  factory GameState.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? userJson;
    try {
      final u = json['user'];
      if (u is Map) userJson = Map<String, dynamic>.from(u);
    } catch (_) {}
    List<dynamic>? skillsJson =
        json['skills'] is List ? json['skills'] as List : null;
    List<dynamic>? questsJson =
        json['quests'] is List ? json['quests'] as List : null;
    List<dynamic>? rewardsJson =
        json['rewards'] is List ? json['rewards'] as List : null;
    List<dynamic>? categoriesJson =
        json['categories'] is List ? json['categories'] as List : null;
    List<dynamic>? betsJson =
        json['bets'] is List ? json['bets'] as List : null;
    List<dynamic>? badgesJson = json['availableBadges'] is List
        ? json['availableBadges'] as List
        : null;

    int safeInt(dynamic v, int fallback) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return fallback;
    }

    Map<String, String> safeKeys(dynamic raw) {
      if (raw is Map) {
        try {
          return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
        } catch (_) {}
      }
      return {};
    }

    return GameState(
      user: userJson != null
          ? UserProfile.fromJson(userJson)
          : UserProfile(
              uid: '1',
              pseudo: 'Héros',
              title: 'Novice',
              globalXp: 0,
              level: 1,
              streak: 0),
      skills: _safeList<Skill>(
          skillsJson, (s) => Skill.fromJson(s as Map<String, dynamic>)),
      quests: _safeList<Quest>(
          questsJson, (q) => Quest.fromJson(q as Map<String, dynamic>)),
      rewards: _safeList<Reward>(
          rewardsJson, (r) => Reward.fromJson(r as Map<String, dynamic>)),
      categories: _safeList<SkillCategory>(categoriesJson,
          (c) => SkillCategory.fromJson(c as Map<String, dynamic>)),
      bets: _safeList<Bet>(
          betsJson, (b) => Bet.fromJson(b as Map<String, dynamic>)),
      availableBadges: _safeList<GameBadge>(
          badgesJson, (b) => GameBadge.fromJson(b as Map<String, dynamic>)),
      shopItems: _safeList<ShopItem>(json['shopItems'],
          (s) => ShopItem.fromJson(s as Map<String, dynamic>)),
      lootBoxes: _safeList<LootBox>(json['lootBoxes'],
          (l) => LootBox.fromJson(l as Map<String, dynamic>)),
      lootBoxProgress: max(0, safeInt(json['lootBoxProgress'], 0)),
      weeklyChestProgress: max(0, safeInt(json['weeklyChestProgress'], 0)),
      weeklyChestWeekStart: _safeDate(json['weeklyChestWeekStart']),
      weeklyChestClaimed: json['weeklyChestClaimed'] == true,
      weeklyXpLog: _parseWeeklyXpLog(json['weeklyXpLog']),
      lastWeeklyLogWeekStart: _safeDate(json['lastWeeklyLogWeekStart']),
      lastPenaltyDate: _safeDate(json['lastPenaltyDate']),
      celebrationPending: false,
      eveningLog: _safeList<EveningEntry>(json['eveningLog'],
          (e) => EveningEntry.fromJson(e as Map<String, dynamic>)),
      dataVersion: safeInt(json['dataVersion'], 0),
      isAccountLinked: json['isAccountLinked'] == true,
      guildOffline: json['guildOffline'] == true,
      currentGuild: (() {
        try {
          final cg = json['currentGuild'];
          if (cg is Map) return Guild.fromJson(Map<String, dynamic>.from(cg));
        } catch (_) {}
        return null;
      })(),
      availableGuilds: _safeList<Guild>(json['availableGuilds'],
          (g) => Guild.fromJson(g as Map<String, dynamic>)),
      myGuilds: _safeList<Guild>(
          json['myGuilds'], (g) => Guild.fromJson(g as Map<String, dynamic>)),
      guildLeaderboard: _safeList<Guild>(json['guildLeaderboard'],
          (g) => Guild.fromJson(g as Map<String, dynamic>)),
      guildMembers: _safeList<GuildMember>(json['guildMembers'],
          (m) => GuildMember.fromJson(m as Map<String, dynamic>)),
      guildInvitations: _safeList<GuildInvitation>(json['guildInvitations'],
          (i) => GuildInvitation.fromJson(i as Map<String, dynamic>)),
      guildQuests: _safeList<GuildQuest>(json['guildQuests'],
          (q) => GuildQuest.fromJson(q as Map<String, dynamic>)),
      guildLogs: _safeList<GuildLog>(json['guildLogs'],
          (l) => GuildLog.fromJson(l as Map<String, dynamic>)),
      guildMessages: _safeList<ChatMessage>(json['guildMessages'],
          (m) => ChatMessage.fromJson(m as Map<String, dynamic>)),
      leaderboard: _safeList<LeaderboardEntry>(json['leaderboard'],
          (l) => LeaderboardEntry.fromJson(l as Map<String, dynamic>)),
      guildEncryptionKeys: safeKeys(json['guildEncryptionKeys']),
    );
  }

  static List<int> _parseWeeklyXpLog(dynamic raw) {
    try {
      if (raw is! List) return List.filled(7, 0);
      final list = <int>[];
      for (final v in raw) {
        if (v is int) {
          list.add(v);
        } else if (v is num) {
          list.add(v.toInt());
        } else {
          list.add(0);
        }
      }
      if (list.length != 7) return List.filled(7, 0);
      return list;
    } catch (_) {
      return List.filled(7, 0);
    }
  }
}

Map<String, dynamic> normalizeImportedGameData(String jsonString) {
  final Object? decoded;
  try {
    decoded = jsonDecode(jsonString);
  } on FormatException {
    throw const FormatException(
        'Le fichier n’est pas un JSON valide : ce n’est pas une sauvegarde Life RPG lisible.');
  }
  if (decoded is! Map) {
    throw const FormatException(
        'Le fichier doit contenir un objet de sauvegarde JSON.');
  }
  final data = Map<String, dynamic>.from(decoded);
  const rootUserFields = {
    'uid',
    'pseudo',
    'avatarUrl',
    'title',
    'globalXp',
    'level',
    'streak',
    'lastCheckIn',
    'badgeIds',
    'badges',
    'coins',
    'soundVolume',
    'soundEnabled',
    'hapticLevel',
    'streakFreezeDaysLeft',
    'streakFreezeActive',
    'streakGraceWeekStart',
    'dailyRewardDay',
    'lastDailyRewardDate',
    'characterParts',
    'unlockedCharacterParts',
    'xpMultiplier',
    'xpBoostUntil',
    'comboDays',
    'lastComboDate',
    'claimedStreakMilestones',
    'referralCode',
    'referredBy',
    'referralSubmitted',
  };
  const knownDataKeys = {
    'user', 'skills', 'quests', 'rewards', 'categories', 'bets',
    'availableBadges', 'shopItems', 'lootBoxes', 'lootBoxProgress',
    'weeklyChestProgress', 'weeklyChestWeekStart', 'weeklyChestClaimed',
    'weeklyXpLog', 'lastWeeklyLogWeekStart', 'lastPenaltyDate',
    'eveningLog', 'currentGuild', 'availableGuilds', 'myGuilds',
    'guildLeaderboard', 'guildMembers', 'guildInvitations', 'guildQuests',
    'guildLogs', 'guildMessages', 'leaderboard', 'guildEncryptionKeys',
    'celebrationPending', 'dataVersion', 'isAccountLinked', 'guildOffline',
    // Legacy formats
    'globalXp', 'level', 'coins', 'streak', 'pseudo', 'uid',
  };
  if (!data.keys.any(knownDataKeys.contains)) {
    throw const FormatException(
        'Aucune donnée de sauvegarde Life RPG reconnue.');
  }
  final rawUser = data['user'];
  if (rawUser != null && rawUser is! Map) {
    throw const FormatException('Le profil de la sauvegarde est invalide.');
  }
  final user =
      rawUser is Map ? Map<String, dynamic>.from(rawUser) : <String, dynamic>{};
  for (final field in rootUserFields) {
    if (!user.containsKey(field) && data.containsKey(field)) {
      user[field] = data[field];
    }
  }
  if (user.isNotEmpty) {
    data['user'] = _normalizeImportedNumericFields(user, {
      'globalXp',
      'level',
      'streak',
      'coins',
      'hapticLevel',
      'streakFreezeDaysLeft',
      'dailyRewardDay',
      'xpMultiplier',
      'soundVolume',
      'comboDays',
    });
    final importedUser = data['user'] as Map<String, dynamic>;
    for (final key in {
      'badgeIds',
      'badges',
      'unlockedCharacterParts',
      'claimedStreakMilestones'
    }) {
      final value = importedUser[key];
      if (value != null && value is! List) {
        throw FormatException('Le champ "user.$key" doit être une liste.');
      }
    }
    final characterParts = importedUser['characterParts'];
    if (characterParts != null && characterParts is! Map) {
      throw const FormatException(
          'Le champ "user.characterParts" doit être un objet.');
    }
  }
  for (final entry in {
    'lastWeeklyLogWeekStart': data['lastWeeklyLogWeekStart'],
    'lastPenaltyDate': data['lastPenaltyDate'],
  }.entries) {
    if (entry.value != null &&
        (entry.value is! String ||
            DateTime.tryParse(entry.value as String) == null)) {
      throw FormatException('La date du champ "${entry.key}" est invalide.');
    }
  }
  final rawWeeklyXp = data['weeklyXpLog'];
  if (rawWeeklyXp is List) {
    final normalized = <int>[];
    for (final value in rawWeeklyXp) {
      if (value == null) {
        normalized.add(0);
      } else if (value is num) {
        normalized.add(value.toInt());
      } else if (value is String && int.tryParse(value.trim()) != null) {
        normalized.add(int.parse(value.trim()));
      } else {
        throw const FormatException(
            'Le journal XP hebdomadaire contient une valeur invalide.');
      }
    }
    data['weeklyXpLog'] = normalized.length > 7
        ? normalized.sublist(normalized.length - 7)
        : [...List<int>.filled(7 - normalized.length, 0), ...normalized];
  }
  data['lootBoxProgress'] = _normalizeImportedNumericFields(
    {'lootBoxProgress': data['lootBoxProgress'] ?? 0},
    {'lootBoxProgress'},
  )['lootBoxProgress'];
  data['weeklyChestProgress'] = _normalizeImportedNumericFields(
    {'weeklyChestProgress': data['weeklyChestProgress'] ?? 0},
    {'weeklyChestProgress'},
  )['weeklyChestProgress'];
  const listKeys = {
    'skills',
    'quests',
    'rewards',
    'categories',
    'bets',
    'availableBadges',
    'shopItems',
    'lootBoxes',
    'eveningLog',
    'availableGuilds',
    'myGuilds',
    'guildLeaderboard',
    'guildMembers',
    'guildInvitations',
    'guildQuests',
    'guildLogs',
    'guildMessages',
    'leaderboard',
  };
  const mapKeys = {'currentGuild', 'guildEncryptionKeys'};
  for (final key in mapKeys) {
    if (data[key] != null && data[key] is! Map) {
      throw FormatException('Le champ "$key" doit être un objet.');
    }
  }
  for (final key in listKeys) {
    if (data[key] != null && data[key] is! List) {
      throw FormatException('Le champ "$key" doit être une liste.');
    }
  }
  final migrated = migrateData(data);
  _validateImportedList(migrated, 'skills', const {'category'});
  _validateImportedList(migrated, 'quests', const {'id', 'title', 'category'});
  _validateImportedList(migrated, 'rewards', const {'id', 'title'});
  _validateImportedList(migrated, 'categories', const {'id', 'label'});
  _validateImportedList(migrated, 'bets', const {'id', 'title', 'deadline'});
  _validateImportedList(migrated, 'availableBadges', const {'id', 'title'});
  _validateImportedList(migrated, 'shopItems', const {'id', 'name', 'type'});
  _validateImportedList(migrated, 'lootBoxes', const {'id', 'name'});
  _validateImportedList(migrated, 'availableGuilds', const {'id', 'name'});
  _validateImportedList(migrated, 'myGuilds', const {'id', 'name'});
  _validateImportedList(migrated, 'guildLeaderboard', const {'id', 'name'});
  _validateImportedList(migrated, 'guildMembers', const {'id'});
  _validateImportedList(migrated, 'guildInvitations', const {'id'});
  _validateImportedList(migrated, 'guildQuests', const {'id', 'title'});
  _validateImportedList(migrated, 'guildLogs', const {'id'});
  _validateImportedList(migrated, 'eveningLog', const {'date', 'text', 'mood'});
  _validateImportedList(migrated, 'guildMessages', const {'id', 'text'});
  _validateImportedList(migrated, 'leaderboard', const {'pseudo'});
  final currentGuild = migrated['currentGuild'];
  if (currentGuild is Map &&
      (currentGuild['id'] == null ||
          currentGuild['name'] == null ||
          currentGuild['id'].toString().trim().isEmpty ||
          currentGuild['name'].toString().trim().isEmpty)) {
    throw const FormatException(
        'La guilde active de la sauvegarde est invalide.');
  }
  try {
    final state = GameState.fromJson(migrated);
    if (migrated['currentGuild'] != null && state.currentGuild == null) {
      throw const FormatException(
          'Le champ "currentGuild" contient des données invalides.');
    }
    for (final entry in {
      'availableGuilds': state.availableGuilds,
      'myGuilds': state.myGuilds,
      'guildLeaderboard': state.guildLeaderboard,
    }.entries) {
      final raw = migrated[entry.key] as List?;
      if (raw != null && entry.value.length != raw.length) {
        throw FormatException(
            'Certaines entrées du champ "${entry.key}" sont invalides.');
      }
    }
    final parsedCounts = <String, int>{
      'skills': state.skills.length,
      'quests': state.quests.length,
      'rewards': state.rewards.length,
      'categories': state.categories.length,
      'bets': state.bets.length,
      'availableBadges': state.availableBadges.length,
      'shopItems': state.shopItems.length,
      'lootBoxes': state.lootBoxes.length,
      'eveningLog': state.eveningLog.length,
      'availableGuilds': state.availableGuilds.length,
      'myGuilds': state.myGuilds.length,
      'guildLeaderboard': state.guildLeaderboard.length,
      'guildMembers': state.guildMembers.length,
      'guildInvitations': state.guildInvitations.length,
      'guildQuests': state.guildQuests.length,
      'guildLogs': state.guildLogs.length,
      'guildMessages': state.guildMessages.length,
      'leaderboard': state.leaderboard.length,
    };
    for (final entry in parsedCounts.entries) {
      final raw = migrated[entry.key];
      if (raw is List && raw.length != entry.value) {
        throw FormatException(
            'Certaines entrées du champ "${entry.key}" sont invalides.');
      }
    }
  } on FormatException {
    rethrow;
  } catch (error) {
    throw FormatException(
        'Les données de sauvegarde ne sont pas reconnues : $error');
  }
  return migrated;
}

Map<String, dynamic> _normalizeImportedNumericFields(
  Map<String, dynamic> values,
  Set<String> fields,
) {
  final normalized = Map<String, dynamic>.from(values);
  for (final field in fields) {
    final value = normalized[field];
    if (value == null || value is num) continue;
    if (value is String) {
      final parsed = num.tryParse(value.trim());
      if (parsed != null && parsed.isFinite) {
        normalized[field] =
            parsed is int || field == 'xpMultiplier' || field == 'soundVolume'
                ? parsed
                : parsed.toInt();
        continue;
      }
    }
    throw FormatException('La valeur du champ "$field" est invalide.');
  }
  return normalized;
}

void _validateImportedList(
  Map<String, dynamic> data,
  String key,
  Set<String> requiredFields,
) {
  final raw = data[key];
  if (raw == null) return;
  if (raw is! List) {
    throw FormatException('Le champ "$key" doit être une liste.');
  }
  for (var i = 0; i < raw.length; i++) {
    final item = raw[i];
    if (item is! Map) {
      throw FormatException('L’entrée $i de "$key" est invalide.');
    }
    final map = Map<String, dynamic>.from(item);
    if (key == 'skills' || key == 'quests') {
      if (map['category'] is! Map) {
        throw FormatException(
            'La catégorie de l’entrée $i de "$key" est invalide.');
      }
      try {
        Map<String, dynamic>.from(map['category'] as Map);
      } catch (_) {
        throw FormatException(
            'La catégorie de l’entrée $i de "$key" est invalide.');
      }
    }
    for (final field in requiredFields) {
      if (map[field] == null || map[field].toString().trim().isEmpty) {
        throw FormatException(
            'Le champ "$field" manque dans l’entrée $i de "$key".');
      }
    }
  }
}

class GameNotifier extends Notifier<GameState> {
  /// Minuteurs de quête optionnels, en mémoire pour la session en cours.
  final Map<String, Timer> _questTimers = {};
  final Map<String, DateTime> _questTimerEnds = {};

  /// Sessions GPS en cours pour la vérification automatique.
  final Map<String, DistanceSession> _distanceSessions = {};
  DateTime? _lastAutoVerifyAt;
  bool _autoVerifyRunning = false;

  /// Dernier rafraîchissement de la clé de chat par guilde (anti-rafale).
  final Map<String, DateTime> _lastKeyRefreshAt = {};
  bool _chatSocketBound = false;
  bool _connectingChat = false;
  Guild? _pendingChatGuild;
  String? _activeGuildId;

  /// Textes des notifications, dans la langue choisie par l'utilisateur.
  Translations get _t => ref.read(translationsProvider);

  /// Heure de fin de journée choisie dans les réglages (0 = minuit).
  int get _dayEndHour => ref.read(settingsProvider).dayEndHour;

  @override
  GameState build() {
    ref.onDispose(() {
      _saveTimer?.cancel();
      _statsPushTimer?.cancel();
      for (final timer in _questTimers.values) {
        timer.cancel();
      }
      _questTimers.clear();
      _questTimerEnds.clear();
      for (final session in _distanceSessions.values) {
        session.cancel();
      }
      _distanceSessions.clear();
      if (_chatSocketBound) {
        ChatService.clearCallbacks();
        _chatSocketBound = false;
      }
      _activeGuildId = null;
    });
    try {
      final savedData = OfflineManager.getData('game_data');
      if (savedData != null && savedData is Map<String, dynamic>) {
        final rawVersion = savedData['dataVersion'];
        final needsMigration =
            rawVersion is! int || rawVersion < currentDataVersion;
        if (needsMigration) {
          final existingBackup = OfflineManager.getData('game_data_backup');
          if (existingBackup == null) {
            OfflineManager.saveData('game_data_backup', savedData);
          }
        }
        final migrated = migrateData(savedData);
        if (needsMigration) {
          OfflineManager.saveData('game_data', migrated);
        }
        var loaded = GameState.fromJson(migrated);
        // Recalcule le niveau avec la nouvelle courbe adoucie si incohérent
        final correctLevel = calculateLevelFromXp(loaded.user.globalXp);
        if (loaded.user.level != correctLevel) {
          loaded =
              loaded.copyWith(user: loaded.user.copyWith(level: correctLevel));
          // Corrige aussi les niveaux de compétences
          final fixedSkills = loaded.skills
              .map((s) => s.copyWith(level: calculateLevelFromXp(s.xp)))
              .toList();
          loaded = loaded.copyWith(skills: fixedSkills);
          OfflineManager.saveData('game_data', loaded.toJson());
        }
        // Nettoie un boost XP ×2 arrivé à expiration sans écraser le multiplicateur de série.
        final boostUntil = loaded.user.xpBoostUntil;
        if (boostUntil != null && DateTime.now().isAfter(boostUntil)) {
          loaded = loaded.copyWith(
            user: loaded.user.copyWith(clearXpBoostUntil: true),
          );
          OfflineManager.saveData('game_data', loaded.toJson());
        }
        final refreshedChest = _refreshWeeklyChest(loaded);
        if (!identical(refreshedChest, loaded)) {
          loaded = refreshedChest;
          OfflineManager.saveData('game_data', loaded.toJson());
        }
        // Les sauvegardes plus anciennes n'ont pas les articles ajoutés
        // depuis (Lunettes, Masque, Chapeau) : on complète le catalogue.
        final withShop = _withShopCatalog(loaded);
        if (!identical(withShop, loaded)) {
          loaded = withShop;
          OfflineManager.saveData('game_data', loaded.toJson());
        }
        // Nettoyage des anciennes sauvegardes : les listes venant du serveur
        // ne sont plus persistées (voir GameState.toJson). On les retire de
        // l'état chargé et on réécrit une sauvegarde allégée.
        if (loaded.hasServerCaches) {
          loaded = loaded.withoutServerCaches();
          OfflineManager.saveData('game_data', loaded.toJson());
        }
        Future.microtask(() {
          try {
            checkBadges();
          } catch (_) {}
        });
        return loaded;
      }
    } catch (e, stacktrace) {
      debugPrint(
          "Erreur critique lors du chargement des données: $e\n$stacktrace");
      // Sauvegarde illisible : on tente la copie de secours avant de repartir
      // sur un état vide, pour ne pas effacer la progression en silence.
      try {
        final backup = OfflineManager.getData('game_data_backup');
        if (backup is Map<String, dynamic>) {
          final restored =
              _withShopCatalog(GameState.fromJson(migrateData(backup)));
          debugPrint(
              'Sauvegarde principale illisible : restauration du backup.');
          OfflineManager.saveData('game_data', restored.toJson());
          Future.microtask(() {
            try {
              checkBadges();
            } catch (_) {}
          });
          return restored;
        }
      } catch (backupError) {
        debugPrint("Restauration du backup impossible: $backupError");
      }
    }
    return _buildDefaultState();
  }

  List<SkillCategory> get defaultCategories => [
        SkillCategory(id: '1', label: 'Physique', iconName: 'fitness_center'),
        SkillCategory(id: '2', label: 'Mental', iconName: 'menu_book'),
        SkillCategory(id: '3', label: 'Discipline', iconName: 'timer'),
        SkillCategory(id: '4', label: 'Social', iconName: 'groups'),
        SkillCategory(id: '5', label: 'Créativité', iconName: 'palette'),
      ];

  GameState _buildDefaultState() {
    final defaultBadges = [
      GameBadge(
          id: 'xp_1000',
          title: 'Apprenti motivé',
          description: 'Atteindre 1000 XP globale',
          icon: '✨'),
      GameBadge(
          id: 'quest_10',
          title: 'Persévérant',
          description: 'Terminer 10 quêtes',
          icon: '📜'),
      GameBadge(
          id: 'streak_3',
          title: 'Régulier',
          description: 'Maintenir une série de 3 jours',
          icon: '🔥'),
      GameBadge(
          id: 'level_10',
          title: 'Vétéran',
          description: 'Atteindre le niveau 10',
          icon: '🎖️'),
      GameBadge(
          id: 'focus_5',
          title: 'Moine Novice',
          description: 'Rester concentré 5 min',
          icon: '🧘'),
      GameBadge(
          id: 'focus_10',
          title: 'Esprit Calme',
          description: 'Rester concentré 10 min',
          icon: '🧠'),
      GameBadge(
          id: 'focus_20',
          title: 'Maître Zen',
          description: 'Rester concentré 20 min',
          icon: '💎'),
      GameBadge(
          id: 'focus_60',
          title: 'Concentration Absolue',
          description: 'Rester concentré 1 heure',
          icon: '🌀'),
      GameBadge(
          id: 'loot_10',
          title: 'Chasseur de Coffres',
          description: 'Ouvrir 10 coffres',
          icon: '🎁',
          isUnlocked: true),
      GameBadge(
          id: 'coins_500',
          title: 'Économiseur',
          description: 'Accumuler 500 pièces',
          icon: '💰',
          isUnlocked: true),
    ];

    return GameState(
      user: UserProfile(
          uid: '1',
          pseudo: 'Héros',
          title: 'Novice',
          globalXp: 0,
          level: 1,
          streak: 0),
      skills: defaultCategories
          .map((cat) => Skill(
              category: cat, xp: 0, level: 1, xpHistory: List.filled(7, 0)))
          .toList(),
      quests: [],
      rewards: [],
      categories: defaultCategories,
      bets: [],
      availableBadges: defaultBadges,
      shopItems: _defaultShopItems(),
      lootBoxes: _defaultLootBoxes(),
      weeklyXpLog: List.filled(7, 0),
    );
  }

  /// Ajoute les articles par défaut absents du catalogue sauvegardé.
  GameState _withShopCatalog(GameState state) {
    final merged = mergeDefaultShopItems(state.shopItems, _defaultShopItems());
    if (merged.length == state.shopItems.length) return state;
    return state.copyWith(shopItems: merged);
  }

  List<ShopItem> _defaultShopItems() => [
        ShopItem(
            id: 'hat_1',
            name: 'Casquette Rouge',
            description: 'Une casquette stylée',
            icon: '🧢',
            cost: 50,
            type: 'character_part',
            value: 'hat_1'),
        ShopItem(
            id: 'hat_2',
            name: 'Chapeau',
            description: 'Un chapeau classique',
            icon: '👒',
            cost: 80,
            type: 'character_part',
            value: 'hat_2'),
        ShopItem(
            id: 'hat_3',
            name: 'Couronne Royale',
            description: 'Une couronne de roi',
            icon: '👑',
            cost: 200,
            type: 'character_part',
            value: 'hat_3'),
        ShopItem(
            id: 'acc_1',
            name: 'Lunettes',
            description: 'Des lunettes élégantes',
            icon: '👓',
            cost: 60,
            type: 'character_part',
            value: 'acc_1'),
        ShopItem(
            id: 'acc_2',
            name: 'Masque',
            description: 'Un masque mystérieux',
            icon: '🎭',
            cost: 80,
            type: 'character_part',
            value: 'acc_2'),
        ShopItem(
            id: 'acc_3',
            name: 'Diadème Étincelant',
            description: 'Un diadème précieux',
            icon: '💎',
            cost: 150,
            type: 'character_part',
            value: 'acc_3'),
        ShopItem(
            id: 'hat_4',
            name: 'Salière Aventurier',
            description: 'Une salière pratique',
            icon: '🧢',
            cost: 100,
            type: 'character_part',
            value: 'hat_4'),
        ShopItem(
            id: 'hat_5',
            name: 'Chapeau Magique',
            description: 'Un chapeau de mage étoilé',
            icon: '🎩',
            cost: 120,
            type: 'character_part',
            value: 'hat_5'),
        ShopItem(
            id: 'acc_4',
            name: 'Breloques d\'Or',
            description: 'Breloques chatoyantes',
            icon: '🔮',
            cost: 90,
            type: 'character_part',
            value: 'acc_4'),
        ShopItem(
            id: 'hair_6',
            name: 'Cheveux Indigo',
            description: 'Des cheveux teints en indigo',
            icon: '💜',
            cost: 40,
            type: 'character_part',
            value: 'hair_6'),
        ShopItem(
            id: 'hair_7',
            name: 'Cheveux Roux',
            description: 'Une teinte rousse flamboyante',
            icon: '🟠',
            cost: 60,
            type: 'character_part',
            value: 'hair_7'),
        ShopItem(
            id: 'outfit_6',
            name: 'Tenue de Ranger',
            description: 'Tenue d\'aventurier des forêts',
            icon: '🏹',
            cost: 60,
            type: 'character_part',
            value: 'outfit_6'),
        ShopItem(
            id: 'outfit_7',
            name: 'Tenue d\'Écuyer',
            description: 'Une armure légère d\'écuyer',
            icon: '🛡️',
            cost: 80,
            type: 'character_part',
            value: 'outfit_7'),
        ShopItem(
            id: 'title_legend',
            name: 'Titre: Légende Vivante',
            description: 'Titre exclusif dans votre profil',
            icon: '🏆',
            cost: 300,
            type: 'character_part',
            value: 'title_legend'),
        ShopItem(
            id: 'title_sage',
            name: 'Titre: Sage Ancien',
            description: 'Titre mystique pour votre profil',
            icon: '📜',
            cost: 200,
            type: 'character_part',
            value: 'title_sage'),
        ShopItem(
            id: 'outfit_8',
            name: 'Tenue bleu marine',
            description: 'Tenue bleu marine',
            icon: '👕',
            cost: 100,
            type: 'character_part',
            value: 'outfit_8'),
        ShopItem(
            id: 'armor_3',
            name: 'Plates d\'acier',
            description: 'Plates d\'acier',
            icon: '🛡️',
            cost: 200,
            type: 'character_part',
            value: 'armor_3'),
        ShopItem(
            id: 'armor_4',
            name: 'Armure du dragon',
            description: 'Armure du dragon',
            icon: '🛡️',
            cost: 500,
            type: 'character_part',
            value: 'armor_4'),
        ShopItem(
            id: 'weapon_3',
            name: 'Bâton magique',
            description: 'Bâton magique',
            icon: '⚔️',
            cost: 150,
            type: 'character_part',
            value: 'weapon_3'),
        ShopItem(
            id: 'weapon_4',
            name: 'Hache de guerre',
            description: 'Hache de guerre',
            icon: '⚔️',
            cost: 250,
            type: 'character_part',
            value: 'weapon_4'),
        ShopItem(
            id: 'frame_3',
            name: 'Or',
            description: 'Or',
            icon: '🖼️',
            cost: 300,
            type: 'character_part',
            value: 'frame_3'),
        ShopItem(
            id: 'frame_4',
            name: 'Arcane',
            description: 'Arcane',
            icon: '🖼️',
            cost: 400,
            type: 'character_part',
            value: 'frame_4'),
        ShopItem(
            id: 'bg_3',
            name: 'Crépuscule',
            description: 'Crépuscule',
            icon: '🌄',
            cost: 150,
            type: 'character_part',
            value: 'bg_3'),
        ShopItem(
            id: 'bg_4',
            name: 'Galaxie',
            description: 'Galaxie',
            icon: '🌄',
            cost: 350,
            type: 'character_part',
            value: 'bg_4'),
        ShopItem(
            id: 'title_slayer',
            name: 'Tueur de dragons',
            description: 'Tueur de dragons',
            icon: '🎖️',
            cost: 400,
            type: 'character_part',
            value: 'title_slayer'),
        ShopItem(
            id: 'freeze_1',
            name: 'Gel de Série ×1',
            description: 'Protège votre série pour un jour',
            icon: '🧊',
            cost: 50,
            type: 'streak_freeze'),
        ShopItem(
            id: 'freeze_3',
            name: 'Gel de Série ×3',
            description: 'Protège votre série 3 jours',
            icon: '🧊🧊🧊',
            cost: 120,
            type: 'streak_freeze'),
        ShopItem(
            id: 'boost_x2',
            name: 'Boost XP ×2 (24h)',
            description: 'Doublez vos XP pendant 24h',
            icon: '⚡',
            cost: 80,
            type: 'boost'),
      ];

  List<LootBox> _defaultLootBoxes() => [
        LootBox(
            id: 'box_bronze',
            name: 'Coffre Bronze',
            icon: '📦',
            questsRequired: 3,
            possibleBadgeIds: ['loot_3', 'coins_50']),
        LootBox(
            id: 'box_silver',
            name: 'Coffre Argent',
            icon: '🎁',
            questsRequired: 7,
            possibleBadgeIds: ['loot_7', 'coins_100']),
        LootBox(
            id: 'box_gold',
            name: 'Coffre Or',
            icon: '🏆',
            questsRequired: 15,
            possibleBadgeIds: ['loot_15', 'coins_300']),
      ];

  Timer? _saveTimer;
  int _saveCounter = 0;
  String? _lastWidgetFingerprint;
  Timer? _statsPushTimer;
  String? _lastPushedStats;
  DateTime? _lastStatsPushAt;

  void _saveAllToHive({bool force = false}) {
    _saveCounter++;
    _saveTimer?.cancel();
    // Debounce: save after 500ms of no mutations, or immediately if forced
    final delay = force ? Duration.zero : const Duration(milliseconds: 500);
    _saveTimer = Timer(delay, () {
      if (!ref.mounted) return;
      try {
        OfflineManager.saveData('game_data', state.toJson());

        final user = state.user;
        final now = DateTime.now();
        final dayEnd = _dayEndHour;
        // Journée logique (tient compte de la fin de journée décalée).
        final logicalToday = dateOnly(now, dayEndHour: dayEnd);
        final todayQuests = state.quests.where((q) {
          if (q.frequency == QuestFrequency.daily) return true;
          if (isSameDay(q.dueDate, now, dayEndHour: dayEnd)) {
            return true;
          }
          return false;
        }).toList();
        final dailyQuests = todayQuests
            .where((q) => q.frequency == QuestFrequency.daily)
            .take(5)
            .toList();

        // Les widgets natifs coûtent 4 appels de plateforme : on ne les met à
        // jour que si quelque chose d'affiché a réellement changé.
        final widgetFingerprint =
            '${user.level}|${user.globalXp}|${user.streak}|'
            '${user.coins}|${user.displayTitle}|${todayQuests.length}|'
            '${logicalToday.year}-${logicalToday.month}-${logicalToday.day}|'
            '${dailyQuests.map((q) => '${q.title}:${q.status.name}').join(',')}';
        if (widgetFingerprint != _lastWidgetFingerprint) {
          _lastWidgetFingerprint = widgetFingerprint;
          WidgetService.updateWidget(
            level: user.level,
            streak: user.streak,
            coins: user.coins,
          );
          WidgetService.updateProgressWidget(
            level: user.level,
            xp: user.globalXp,
            xpForCurrent: xpForLevel(user.level),
            xpForNext: xpForLevel(user.level + 1),
            streak: user.streak,
            coins: user.coins,
            title: user.displayTitle,
          );
          WidgetService.updateDailyQuestsWidget(dailyQuests);
          WidgetService.updateCalendarWidget(
            year: logicalToday.year,
            month: logicalToday.month,
            todayDay: logicalToday.day,
            quests: todayQuests,
          );
        }

        // Les classements lisent les stats serveur : on les pousse dès qu'elles
        // changent (et pas seulement au prochain lancement de l'app).
        _scheduleStatsPush();

        // Periodic Hive compaction (every 50 saves)
        if (_saveCounter % 50 == 0) {
          _compactHive();
        }
      } catch (e) {
        debugPrint("Erreur lors de la sauvegarde Hive: $e");
      }
    });
  }

  /// Empreinte des statistiques affichées dans les classements.
  String _statsFingerprint() {
    final user = state.user;
    final completed =
        state.quests.where((q) => q.status == QuestStatus.completed).length;
    return '${user.level}|${user.globalXp}|${user.coins}|${user.streak}|'
        '$completed|${user.badgeIds.join(',')}';
  }

  /// Programme un envoi des statistiques si elles ont changé (debounce 3 s).
  void _scheduleStatsPush() {
    if (!state.isAccountLinked) return;
    if (_statsFingerprint() == _lastPushedStats) return;
    _statsPushTimer?.cancel();
    _statsPushTimer = Timer(const Duration(seconds: 3), () {
      if (ref.mounted) _pushStatsNow();
    });
  }

  /// Statistiques publiques envoyées pour les classements.
  Map<String, dynamic> _publicStatsMap() {
    final user = state.user;
    return <String, dynamic>{
      'level': user.level,
      'globalXp': user.globalXp,
      'coins': user.coins,
      'streak': user.streak,
      'badgeIds': user.badgeIds,
      'total_quests_completed':
          state.quests.where((q) => q.status == QuestStatus.completed).length,
    };
  }

  /// Fusionne les statistiques du serveur en gardant le maximum local.
  /// La série n'est jamais reprise du serveur : elle dépend des jours et un
  /// ancien score serveur ne doit pas annuler une série perdue localement.
  /// Retourne vrai si l'état local a changé.
  bool _mergeMaxUserStats(Map<String, dynamic> data) {
    final user = state.user;
    final remoteLevel = (data['level'] as num?)?.toInt();
    final remoteGlobalXp = (data['globalXp'] as num?)?.toInt();
    final remoteCoins = (data['coins'] as num?)?.toInt();
    final remoteStreak = (data['streak'] as num?)?.toInt();
    final newLevel =
        remoteLevel != null ? max(user.level, remoteLevel) : user.level;
    final newGlobalXp = remoteGlobalXp != null
        ? max(user.globalXp, remoteGlobalXp)
        : user.globalXp;
    final newCoins =
        remoteCoins != null ? max(user.coins, remoteCoins) : user.coins;
    // Nouvel appareil sans historique local : on peut reprendre la série du
    // serveur. Sinon la série locale fait foi (perte, joker, gel).
    final newStreak = user.lastDailyRewardDate == null &&
            user.streak == 0 &&
            remoteStreak != null
        ? max(0, remoteStreak)
        : user.streak;
    if (newLevel == user.level &&
        newGlobalXp == user.globalXp &&
        newCoins == user.coins &&
        newStreak == user.streak) {
      return false;
    }
    state = state.copyWith(
      user: state.user.copyWith(
        level: newLevel,
        globalXp: newGlobalXp,
        coins: newCoins,
        streak: newStreak,
      ),
    );
    return true;
  }

  /// Envoie level/XP/pièces/streak/badges au serveur même quand la sauvegarde
  /// complète est chiffrée E2E : ce sont les seuls champs des classements.
  Future<void> _pushStatsNow() async {
    if (!ref.mounted || !state.isAccountLinked) return;
    final fingerprint = _statsFingerprint();
    if (fingerprint == _lastPushedStats) return;
    // Ce point d'entrée est limité à 30 requêtes/minute côté serveur.
    final last = _lastStatsPushAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 5)) {
      _statsPushTimer = Timer(const Duration(seconds: 5), _pushStatsNow);
      return;
    }
    _lastStatsPushAt = DateTime.now();
    final res = await ServerService.pushStats(_publicStatsMap());
    if (res != null) _lastPushedStats = fingerprint;
  }

  Future<void> _compactHive() async {
    try {
      final box = Hive.box('game_data');
      await box.compact();
      debugPrint('Hive compaction completed');
    } catch (e) {
      debugPrint('Hive compaction failed: $e');
    }
  }

  List<int> _trimHistory(List<int> history, int newValue) {
    final updated = List<int>.from(history)..add(newValue);
    return updated.length > 7 ? updated.sublist(updated.length - 7) : updated;
  }

  bool _listsDiffer(List<Bet> a, List<Bet> b) {
    if (a.length != b.length) return true;
    for (int i = 0; i < a.length; i++) {
      if (a[i].status != b[i].status) return true;
    }
    return false;
  }

  bool _unlockBadge(List<String> badgeIds, String id, String title,
      {String? prefix}) {
    if (!badgeIds.contains(id)) {
      badgeIds.add(id);
      NotificationService.showFeedback(
        prefix ?? _t.notif('badgeTitle'),
        _t.notif('badgeBody', {'title': title}),
      );
      return true;
    }
    return false;
  }

  // ====== ÉCONOMIE ======

  int get coins => state.user.coins;

  /// Quêtes terminées aujourd'hui (toutes fréquences confondues).
  int get completedToday {
    final now = DateTime.now();
    final dayEnd = _dayEndHour;
    return state.quests
        .where((q) =>
            q.status == QuestStatus.completed &&
            isSameDay(q.lastCompletedDate, now, dayEndHour: dayEnd))
        .length;
  }

  void addCoins(int amount, {bool save = true}) {
    state = state.copyWith(
        user: state.user.copyWith(coins: max(0, state.user.coins + amount)));
    if (save) _saveAllToHive();
  }

  bool spendCoins(int amount) {
    if (state.user.coins < amount) return false;
    state = state.copyWith(
        user: state.user.copyWith(coins: state.user.coins - amount));
    _saveAllToHive();
    return true;
  }

  // ====== BOUTIQUE ======

  bool buyItem(String itemId) {
    final item = state.shopItems.where((s) => s.id == itemId).firstOrNull;
    if (item == null) return false;

    final partId = item.partId;
    if (partId != null) {
      if (state.user.hasPart(partId)) {
        NotificationService.showFeedback(
            _t.notif('alreadyOwnedTitle'), _t.notif('alreadyOwnedItem'));
        return false;
      }
    }
    if (partId == null && item.type == 'title' && item.value != null) {
      if (state.user.badgeIds.contains('title_${item.value}')) {
        NotificationService.showFeedback(
            _t.notif('alreadyOwnedTitle'), _t.notif('alreadyOwnedTitleItem'));
        return false;
      }
    }

    if (!spendCoins(item.cost)) {
      NotificationService.showFeedback(
          _t.notEnoughCoins, _t.notif('noCoinsBody'));
      return false;
    }

    if (item.type == 'streak_freeze') {
      final count = item.id == 'freeze_3' ? 3 : 1;
      state = state.copyWith(
          user: state.user.copyWith(
              streakFreezeDaysLeft: state.user.streakFreezeDaysLeft + count));
      NotificationService.showFeedback(
        _t.notif('purchaseTitle'),
        _t.notif('freezeExtended', {'days': count}),
      );
    } else if (partId == null && item.type == 'title') {
      final currentBadgeIds = List<String>.from(state.user.badgeIds);
      currentBadgeIds.add('title_${item.value}');
      state =
          state.copyWith(user: state.user.copyWith(badgeIds: currentBadgeIds));
      NotificationService.showFeedback(
        _t.notif('purchaseTitle'),
        _t.notif('titleUnlockedBody', {'name': item.value ?? ''}),
      );
    } else if (partId != null) {
      final parts = List<String>.from(state.user.unlockedCharacterParts);
      parts.add(partId);
      final currentParts = Map<String, String>.from(state.user.characterParts);
      final cat = UserProfile.allParts
          .where((p) => p.id == partId)
          .firstOrNull
          ?.category;
      if (cat != null) currentParts[cat] = partId;
      // Les anciennes versions reconnaissent un titre acheté à son badge.
      final badges = List<String>.from(state.user.badgeIds);
      for (final entry in UserProfile.legacyTitleBadges.entries) {
        if (entry.value == partId) badges.add(entry.key);
      }
      state = state.copyWith(
          user: state.user.copyWith(
              unlockedCharacterParts: parts,
              characterParts: currentParts,
              badgeIds: badges));
      NotificationService.showFeedback(
        _t.notif('partUnlockedTitle'),
        _t.notif('partUnlockedBody', {'name': item.name}),
      );
    } else if (item.type == 'boost') {
      final until = DateTime.now().add(const Duration(hours: 24));
      state = state.copyWith(user: state.user.copyWith(xpBoostUntil: until));
      NotificationService.showFeedback(
          _t.notif('boostTitle'), _t.notif('boostBody'));
    }

    _saveAllToHive();
    return true;
  }

  // ====== RÉCOMPENSE QUOTIDIENNE ======

  void claimDailyReward() {
    // Applique d'abord les pénalités et le joker hebdomadaire si la journée
    // a changé (l'app peut rester ouverte plusieurs jours).
    checkDailyPenalties();
    final now = DateTime.now();
    final user = state.user;
    final lastReward = user.lastDailyRewardDate;
    final dayEnd = _dayEndHour;
    int newDay = 1;

    if (lastReward != null && isSameDay(lastReward, now, dayEndHour: dayEnd)) {
      return;
    }

    // Série quotidienne : continuer si la dernière récompense date de la
    // journée de jeu précédente, repartir à 1 sinon.
    if (lastReward != null &&
        daysBetweenDates(lastReward, now, dayEndHour: dayEnd) == 1) {
      newDay = (user.dailyRewardDay % 7) + 1;
    }

    final rewards = [10, 15, 25, 40, 60, 80, 150];
    final coinsGained = rewards[newDay - 1];
    final newMultiplier = min(2.0, (user.xpMultiplier + 0.1).toDouble());

    state = state.copyWith(
        user: state.user.copyWith(
      coins: user.coins + coinsGained,
      dailyRewardDay: newDay,
      lastDailyRewardDate: now,
      streak: user.streak + 1,
      xpMultiplier: newMultiplier,
    ));

    _checkStreakMilestones();

    NotificationService.showFeedback(
      _t.notif('dailyRewardTitle'),
      _t.notif('dailyRewardBody', {
        'day': newDay,
        'coins': coinsGained,
        'mult': newMultiplier.toStringAsFixed(1),
      }),
    );
    if (state.user.soundVolume > 0 || state.user.hapticLevel > 0) {
      AudioService.playSuccess(
          volume: state.user.soundVolume, hapticLevel: state.user.hapticLevel);
    }
    _saveAllToHive();
  }

  // ====== PÉNALITÉ QUOTIDIENNE ======

  void checkDailyPenalties() {
    final now = DateTime.now();
    final dayEnd = _dayEndHour;
    if (state.lastPenaltyDate != null &&
        isSameDay(state.lastPenaltyDate!, now, dayEndHour: dayEnd)) {
      return;
    }
    state = _refreshWeeklyChest(state);

    int streakFreezeLeft = state.user.streakFreezeDaysLeft;
    bool usedFreeze = false;

    // Une quête terminée sur une période passée est simplement réinitialisée
    // pour la période en cours : elle a bien été faite, donc aucune pénalité.
    // Les quêtes hebdomadaires et mensuelles suivaient la même règle et
    // restaient cochées pour toujours.
    final resetQuests = state.quests.map((q) {
      if (q.status != QuestStatus.completed) return q;
      if (!shouldResetCompletedQuest(q.frequency, q.lastCompletedDate, now,
          dayEndHour: dayEnd)) {
        return q;
      }
      return q.copyWith(status: QuestStatus.todo);
    }).toList();

    int penalty = 0;
    for (final quest
        in state.quests.where((q) => q.frequency == QuestFrequency.daily)) {
      // Une quête créée aujourd'hui n'a pas encore eu l'occasion d'être faite.
      if (daysBetweenDates(quest.createdAt, now, dayEndHour: dayEnd) < 1) {
        continue;
      }
      final last = quest.lastCompletedDate;
      // Faite aujourd'hui ou hier : rien à signaler.
      if (last != null &&
          daysBetweenDates(last, now, dayEndHour: dayEnd) <= 1) {
        continue;
      }
      if (streakFreezeLeft > 0) {
        streakFreezeLeft--;
        usedFreeze = true;
      } else {
        penalty += quest.xpRewardValue ~/ 2;
      }
    }

    // La série se casse après une journée entière sans récompense quotidienne.
    // Une journée manquée est pardonnée une fois par semaine par un joker
    // automatique : la série est conservée et un message l'explique.
    final lastReward = state.user.lastDailyRewardDate;
    final missedDays = lastReward == null
        ? 0
        : daysBetweenDates(lastReward, now, dayEndHour: dayEnd) - 1;
    final streakRecovery = resolveMissedStreak(
      streak: state.user.streak,
      missedDays: missedDays,
      graceWeekStart: state.user.streakGraceWeekStart,
      freezeDaysLeft: streakFreezeLeft,
      now: now,
      dayEndHour: dayEnd,
    );
    streakFreezeLeft = streakRecovery.freezeDaysLeft;
    usedFreeze = usedFreeze || streakRecovery.usedFreeze;
    final streakBroken = streakRecovery.broken;

    final user = state.user;
    // Un jour complet sans combo validé remet le compteur à zéro.
    final comboExpired =
        isComboExpired(user.lastComboDate, now, dayEndHour: dayEnd);
    int? newGlobalXp;
    int? newCoins;

    if (penalty > 0) {
      newGlobalXp = max(0, user.globalXp - penalty);
      newCoins = max(0, user.coins - (penalty ~/ 10));
    }

    state = state.copyWith(
      quests: resetQuests,
      user: user.copyWith(
        globalXp: newGlobalXp ?? user.globalXp,
        level: newGlobalXp != null ? _calculateLevel(newGlobalXp) : user.level,
        coins: newCoins ?? user.coins,
        xpMultiplier: penalty > 0 ? 1.0 : user.xpMultiplier,
        comboDays: comboExpired ? 0 : user.comboDays,
        streak: streakBroken ? 0 : user.streak,
        streakFreezeDaysLeft: streakFreezeLeft,
        streakGraceWeekStart: streakRecovery.graceWeekStart,
      ),
      lastPenaltyDate: now,
    );

    if (streakBroken) {
      NotificationService.showFeedback(
          _t.notif('streakLostTitle'), _t.notif('streakLostBody'));
    }
    if (usedFreeze) {
      NotificationService.showFeedback(
          _t.notif('freezeUsedTitle'), _t.notif('freezeUsedBody'));
    }
    if (penalty > 0) {
      NotificationService.showFeedback(
        _t.notif('penaltyTitle'),
        _t.notif('penaltyBody', {
          'xp': penalty,
          'coins': penalty ~/ 10,
        }),
      );
    }
    if (streakRecovery.usedGrace) {
      NotificationService.showFeedback(
          _t.notif('streakGraceTitle'), _t.notif('streakGraceBody'));
    }
    _saveAllToHive();
  }

  // ====== STREAK FREEZE ======

  void activateStreakFreeze() {
    if (!spendCoins(50)) return;
    state = state.copyWith(
        user: state.user.copyWith(
            streakFreezeDaysLeft: state.user.streakFreezeDaysLeft + 1));
    NotificationService.showFeedback(
        _t.notif('streakFrozenTitle'), _t.notif('streakFrozenBody'));
    _saveAllToHive();
  }

  // ====== COFFRES / LOOT BOXES ======

  /// Quêtes à terminer dans la journée pour valider le combo.
  static const int comboDailyTarget = 3;

  /// Quêtes à terminer dans la semaine pour ouvrir le coffre hebdomadaire.
  static const int weeklyChestTarget = 10;

  /// Lundi 00:00 de la semaine en cours.
  DateTime get _currentWeekStart =>
      weekStartFor(DateTime.now(), dayEndHour: _dayEndHour);

  /// Remet le coffre hebdomadaire à zéro si la semaine a changé.
  GameState _refreshWeeklyChest(GameState s) {
    final now = DateTime.now();
    final dayEnd = _dayEndHour;
    if (shouldResetWeeklyChest(s.weeklyChestWeekStart, now,
        dayEndHour: dayEnd)) {
      return s.copyWith(
        weeklyChestProgress: 0,
        weeklyChestWeekStart: weekStartFor(now, dayEndHour: dayEnd),
        weeklyChestClaimed: false,
      );
    }
    return s;
  }

  /// Valide le combo du jour dès la 3e quête terminée.
  void _updateDailyCombo(List<Quest> quests) {
    final now = DateTime.now();
    final dayEnd = _dayEndHour;
    final completed = quests
        .where((q) =>
            q.status == QuestStatus.completed &&
            isSameDay(q.lastCompletedDate, now, dayEndHour: dayEnd))
        .length;
    final result = resolveDailyCombo(
      completedToday: completed,
      comboDays: state.user.comboDays,
      lastComboDate: state.user.lastComboDate,
      dailyTarget: comboDailyTarget,
      now: now,
      dayEndHour: dayEnd,
    );
    if (result == null) return;
    state = state.copyWith(
      user: state.user.copyWith(
        comboDays: result.comboDays,
        lastComboDate: now,
        coins: state.user.coins + result.coinReward,
      ),
    );
    NotificationService.showFeedback(
      _t.notif('comboTitle'),
      _t.notif('comboBody', {
        'days': result.comboDays,
        'coins': result.coinReward,
      }),
    );
  }

  /// Ouvre le coffre hebdomadaire si assez de quêtes ont été terminées.
  String? openWeeklyChest() {
    state = _refreshWeeklyChest(state);
    if (state.weeklyChestClaimed ||
        state.weeklyChestProgress < weeklyChestTarget) {
      return null;
    }
    const coinReward = 100;
    state = state.copyWith(
      user: state.user.copyWith(
        coins: state.user.coins + coinReward,
        streakFreezeDaysLeft: state.user.streakFreezeDaysLeft + 1,
      ),
      weeklyChestClaimed: true,
    );
    _saveAllToHive();
    final t = ref.read(translationsProvider);
    return '+$coinReward ${t.coinsLabel.toLowerCase()} · +1 ${t.streakFreezeLabel}';
  }

  void addLootBoxProgress({bool save = true}) {
    state = state.copyWith(lootBoxProgress: state.lootBoxProgress + 1);
    if (save) _saveAllToHive();
  }

  void removeLootBoxProgress({bool save = true}) {
    state = state.copyWith(lootBoxProgress: max(0, state.lootBoxProgress - 1));
    if (save) _saveAllToHive();
  }

  String? openLootBox({String? boxId}) {
    if (state.lootBoxes.isEmpty) return null;
    final eligible = state.lootBoxes
        .where((b) => state.lootBoxProgress >= b.questsRequired)
        .toList();
    if (eligible.isEmpty) return null;

    LootBox? box;
    if (boxId != null) {
      box = eligible.where((b) => b.id == boxId).firstOrNull;
    } else {
      // Par défaut, ouvre le meilleur coffre accessible.
      eligible.sort((a, b) => b.questsRequired.compareTo(a.questsRequired));
      box = eligible.first;
    }
    if (box == null) return null;
    final coinReward = 20 + Random().nextInt(80);

    bool gotBadge = false;
    List<String>? currentBadgeIds;
    if (Random().nextDouble() < 0.3) {
      currentBadgeIds = List<String>.from(state.user.badgeIds);
      _unlockBadge(currentBadgeIds, 'loot_found', 'Chercheur de Trésor 🎲',
          prefix: _t.notif('badgeSpecialTitle'));
      gotBadge = true;
    }

    state = state.copyWith(
      user: state.user.copyWith(
        coins: max(0, state.user.coins + coinReward),
        badgeIds: currentBadgeIds ?? state.user.badgeIds,
      ),
      lootBoxProgress: state.lootBoxProgress - box.questsRequired,
    );
    _saveAllToHive();

    // Build localized message using current locale (fallback to fr-style if needed)
    final t = ref.read(translationsProvider);
    final msg =
        '+$coinReward ${t.coinsLabel.toLowerCase()}${gotBadge ? '\n🎲 ${t.lootBoxBadgeUnlocked}' : ''}';
    return msg;
  }

  void dismissCelebration() {
    state = state.copyWith(celebrationPending: false);
  }

  // ====== AUDIO / HAPTICS ======

  void setSoundVolume(double volume) {
    state = state.copyWith(
        user: state.user.copyWith(soundVolume: volume.clamp(0.0, 1.0)));
    _saveAllToHive();
  }

  void setHapticLevel(int level) {
    state = state.copyWith(
        user: state.user.copyWith(hapticLevel: level.clamp(0, 3)));
    _saveAllToHive();
  }

  // ====== BADGES & FOMO ======

  void checkBadges() {
    final user = state.user;
    final completedQuestsCount =
        state.quests.where((q) => q.status == QuestStatus.completed).length;
    final currentBadgeIds = List<String>.from(user.badgeIds);
    bool changed = false;

    if (user.globalXp >= 1000) {
      changed = _unlockBadge(currentBadgeIds, 'xp_1000', 'Apprenti motivé') ||
          changed;
    }
    if (completedQuestsCount >= 10) {
      changed =
          _unlockBadge(currentBadgeIds, 'quest_10', 'Persévérant') || changed;
    }
    if (user.streak >= 3) {
      changed =
          _unlockBadge(currentBadgeIds, 'streak_3', 'Régulier') || changed;
    }
    if (user.level >= 10) {
      changed = _unlockBadge(currentBadgeIds, 'level_10', 'Vétéran') || changed;
    }
    if (user.coins >= 500) {
      changed =
          _unlockBadge(currentBadgeIds, 'coins_500', 'Économiseur') || changed;
    }

    if (changed) {
      state = state.copyWith(user: user.copyWith(badgeIds: currentBadgeIds));
      if (state.user.soundVolume > 0 || state.user.hapticLevel > 0) {
        AudioService.playLevelUp(
            volume: state.user.soundVolume,
            hapticLevel: state.user.hapticLevel);
      }
      _saveAllToHive();
    }
  }

  // ====== PERSONNALISATION ======

  void selectCharacterPart(String partId) {
    final def = UserProfile.allParts.where((p) => p.id == partId).firstOrNull;
    if (def == null) return;
    if (!state.user.hasPart(partId)) return;
    final parts = Map<String, String>.from(state.user.characterParts);
    parts[def.category] = partId;
    state = state.copyWith(user: state.user.copyWith(characterParts: parts));
    _saveAllToHive();
  }

  void _checkCharacterPartUnlocks() {
    final user = state.user;
    final currentParts = List<String>.from(user.unlockedCharacterParts);
    bool changed = false;

    for (final part in UserProfile.allParts) {
      if (!currentParts.contains(part.id) && user.canUnlockPart(part.id)) {
        currentParts.add(part.id);
        changed = true;
        NotificationService.showFeedback(
          _t.notif('newPartTitle'),
          _t.notif('newPartBody', {'name': part.label}),
        );
      }
    }

    if (changed) {
      final parts = Map<String, String>.from(user.characterParts);
      for (final part in UserProfile.allParts) {
        if (currentParts.contains(part.id) && parts[part.category] == null) {
          parts[part.category] = part.id;
        }
      }
      state = state.copyWith(
          user: user.copyWith(
              unlockedCharacterParts: currentParts, characterParts: parts));
      if (state.user.soundVolume > 0 || state.user.hapticLevel > 0) {
        AudioService.playLevelUp(
            volume: state.user.soundVolume,
            hapticLevel: state.user.hapticLevel);
      }
      _saveAllToHive();
    }
  }

  /// Multiplicateur XP réellement appliqué (le boost ×2 expire après 24 h).
  double get _activeXpMultiplier => state.user.effectiveXpMultiplier;

  // ====== PALIERS DE STREAK ======

  void _checkStreakMilestones() {
    final user = state.user;
    final current = List<int>.from(user.claimedStreakMilestones);
    bool changed = false;

    for (final milestone in UserProfile.streakMilestones) {
      if (user.streak >= milestone && !current.contains(milestone)) {
        current.add(milestone);
        final coins = UserProfile.milestoneCoins[milestone] ?? 0;
        state = state.copyWith(
            user: state.user.copyWith(
                coins: state.user.coins + coins,
                claimedStreakMilestones: current));
        changed = true;
        NotificationService.showFeedback(
          _t.notif('milestoneTitle'),
          _t.notif('milestoneBody', {'days': milestone, 'coins': coins}),
        );
      }
    }

    if (changed) {
      if (state.user.soundVolume > 0 || state.user.hapticLevel > 0) {
        AudioService.playLevelUp(
            volume: state.user.soundVolume,
            hapticLevel: state.user.hapticLevel);
      }
      _saveAllToHive();
    }
  }

  List<Map<String, dynamic>> getStreakMilestones() {
    final user = state.user;
    return UserProfile.streakMilestones
        .map((day) => <String, dynamic>{
              'day': day,
              'coins': UserProfile.milestoneCoins[day],
              'claimed': user.hasClaimedMilestone(day),
            })
        .toList();
  }

  // ====== QUESTION DU SOIR ======

  bool canSubmitEveningEntry() {
    final today = DateTime.now();
    final dayEnd = _dayEndHour;
    return !state.eveningLog
        .any((e) => isSameDay(e.date, today, dayEndHour: dayEnd));
  }

  void submitEveningEntry(String text, String mood) {
    if (!canSubmitEveningEntry()) return;
    const coinReward = 10;
    final entry = EveningEntry(
        date: DateTime.now(), text: text, mood: mood, coinReward: coinReward);
    state = state.copyWith(
      eveningLog: [...state.eveningLog, entry],
      user: state.user.copyWith(coins: state.user.coins + coinReward),
    );
    NotificationService.showFeedback(
      _t.notif('eveningTitle'),
      _t.notif('eveningBody', {'coins': coinReward}),
    );
    _saveAllToHive();
  }

  void updateEveningEntry(String id, String text, String mood) {
    final updatedLog = state.eveningLog.map((e) {
      if (e.id == id) {
        return e.copyWith(text: text, mood: mood);
      }
      return e;
    }).toList();
    state = state.copyWith(eveningLog: updatedLog);
    _saveAllToHive();
  }

  void deleteEveningEntry(String id) {
    final entry = state.eveningLog.where((e) => e.id == id).firstOrNull;
    if (entry == null) return;
    state = state.copyWith(
      eveningLog: state.eveningLog.where((e) => e.id != id).toList(),
      user: state.user
          .copyWith(coins: max(0, state.user.coins - entry.coinReward)),
    );
    NotificationService.showFeedback(
      _t.notif('eveningDeletedTitle'),
      entry.coinReward > 0
          ? _t.notif('eveningDeletedCoins', {'coins': entry.coinReward})
          : _t.notif('eveningDeletedEntry'),
    );
    _saveAllToHive();
  }

  void addFocusXp(int minutes) {
    final bonus = levelBonusFactor(state.user.level);
    final xpGain = (minutes * 5 * bonus * _activeXpMultiplier).round();
    final newGlobalXp = state.user.globalXp + xpGain;

    final currentBadgeIds = List<String>.from(state.user.badgeIds);

    final focusPrefix = _t.notif('badgeFocusTitle');
    if (minutes >= 60) {
      _unlockBadge(currentBadgeIds, 'focus_60', 'Concentration Absolue',
          prefix: focusPrefix);
    }
    if (minutes >= 20) {
      _unlockBadge(currentBadgeIds, 'focus_20', 'Maître Zen',
          prefix: focusPrefix);
    }
    if (minutes >= 10) {
      _unlockBadge(currentBadgeIds, 'focus_10', 'Esprit Calme',
          prefix: focusPrefix);
    }
    if (minutes >= 5) {
      _unlockBadge(currentBadgeIds, 'focus_5', 'Moine Novice',
          prefix: focusPrefix);
    }

    state = state.copyWith(
      user: state.user.copyWith(
        globalXp: newGlobalXp,
        level: _calculateLevel(newGlobalXp),
        badgeIds: currentBadgeIds,
      ),
    );
    if (minutes > 0) _addWeeklyXp(xpGain);
    _checkCharacterPartUnlocks();
    _saveAllToHive();
  }

  /// Réorganise les quêtes.
  ///
  /// L'affichage groupe les étapes sous leur objectif : on déplace donc
  /// l'élément dans son groupe. Déplacer l'index dans la liste brute faisait
  /// revenir une étape sous son objectif (« élastique ») et pouvait poser un
  /// objectif au milieu des étapes d'un autre.
  void reorderQuests(String questId, String? beforeQuestId) {
    final quests = state.quests;
    final moved = quests.where((q) => q.id == questId).firstOrNull;
    if (moved == null) return;

    final ids = quests.map((q) => q.id).toSet();
    bool isStep(Quest q) => q.parentId != null && ids.contains(q.parentId);

    final topLevel = quests.where((q) => !isStep(q)).toList();
    final parentId = isStep(moved) ? moved.parentId : null;
    final siblings = parentId == null
        ? topLevel
        : quests.where((q) => q.parentId == parentId).toList();

    // La cible peut être d'un autre niveau (étape lâchée avant un objectif, ou
    // l'inverse) : on prend l'objectif de la cible comme repère.
    String? anchorId = beforeQuestId;
    final anchor = quests.where((q) => q.id == anchorId).firstOrNull;
    if (anchor != null) {
      if (parentId == null && isStep(anchor)) {
        anchorId = anchor.parentId;
      } else if (parentId != null && !isStep(anchor)) {
        anchorId = null;
      }
    }

    final reordered = List<Quest>.from(siblings)
      ..removeWhere((q) => q.id == questId);
    final index = anchorId == null
        ? reordered.length
        : reordered.indexWhere((q) => q.id == anchorId);
    reordered.insert(index == -1 ? reordered.length : index, moved);

    // Liste brute reconstruite : chaque objectif suivi de ses étapes.
    final items = <Quest>[];
    for (final goal in topLevel) {
      items.add(goal);
      items.addAll(goal.id == parentId
          ? reordered
          : quests.where((q) => q.parentId == goal.id));
    }
    state = state.copyWith(quests: items);
    _saveAllToHive();
  }

  void reorderSkills(int oldIndex, int newIndex) {
    final items = List<Skill>.from(state.skills);
    final item = items.removeAt(oldIndex);
    items.insert(newIndex, item);
    final categories = items.map((s) => s.category).toList();
    state = state.copyWith(skills: items, categories: categories);
    _saveAllToHive();
  }

  /// XP/coins reward cap for a bet, based on the linked quests' base difficulty.
  /// Prevents betting millions of XP on a single easy quest: max reward = 3x
  /// the sum of the linked quests' difficulty xpBase.
  static const int betXpMultiplier = 3;

  int maxBetRewardXp(List<String> linkedQuestIds) {
    if (linkedQuestIds.isEmpty) return 300;
    final linked = state.quests.where((q) => linkedQuestIds.contains(q.id));
    if (linked.isEmpty) return 300;
    return linked.fold(
        0, (sum, q) => sum + q.difficulty.xpBase * betXpMultiplier);
  }

  void addBet(Bet bet) {
    final cap = maxBetRewardXp(bet.linkedQuestIds);
    final clamped = bet.copyWith(
      rewardXp: bet.rewardXp.clamp(0, cap),
      penaltyXp: bet.penaltyXp.clamp(0, cap),
    );
    state = state.copyWith(bets: [...state.bets, clamped]);
    _saveAllToHive();
    NotificationService.scheduleQuestReminder(
      bet.id,
      _t.notif('betReminderTitle', {'title': bet.title}),
      bet.deadline,
      _t,
    );
  }

  void checkBets() {
    final now = DateTime.now();
    final updatedBets = <Bet>[];
    int xpAdjustment = 0;

    for (final bet in state.bets) {
      if (bet.status == BetStatus.active && now.isAfter(bet.deadline)) {
        if (bet.linkedQuestIds.isEmpty) {
          updatedBets.add(bet);
          continue;
        }
        bool allCompleted = true;
        for (final qId in bet.linkedQuestIds) {
          final fallbackCategory = state.categories.isNotEmpty
              ? state.categories.first
              : SkillCategory(id: '0', label: 'Général');
          final quest = state.quests.firstWhere((q) => q.id == qId,
              orElse: () => Quest(
                  id: '',
                  title: '',
                  description: '',
                  difficulty: Difficulty.easy,
                  category: fallbackCategory));
          if (quest.id.isEmpty || quest.status != QuestStatus.completed) {
            allCompleted = false;
            break;
          }
        }
        if (allCompleted) {
          updatedBets.add(bet.copyWith(status: BetStatus.won));
          xpAdjustment += bet.rewardXp;
        } else {
          updatedBets.add(bet.copyWith(status: BetStatus.lost));
          xpAdjustment -= bet.penaltyXp;
        }
      } else {
        updatedBets.add(bet);
      }
    }

    if (xpAdjustment != 0) {
      final newGlobalXp = max(0, state.user.globalXp + xpAdjustment);
      state = state.copyWith(
        user: state.user.copyWith(
            globalXp: newGlobalXp, level: _calculateLevel(newGlobalXp)),
        bets: updatedBets,
      );
      _saveAllToHive();
    } else if (_listsDiffer(updatedBets, state.bets)) {
      state = state.copyWith(bets: updatedBets);
      _saveAllToHive();
    }
  }

  void addCategory(String label, String iconName) {
    final newCategory = SkillCategory(
        id: DateTime.now().toString(), label: label, iconName: iconName);
    state = state.copyWith(categories: [
      ...state.categories,
      newCategory
    ], skills: [
      ...state.skills,
      Skill(
          category: newCategory, xp: 0, level: 1, xpHistory: List.filled(7, 0))
    ]);
    _saveAllToHive();
  }

  void deleteCategory(String categoryId) {
    final remaining =
        state.categories.where((c) => c.id != categoryId).toList();
    final fallback = remaining.isEmpty ? null : remaining.first;

    // Les quêtes gardaient l'ancienne catégorie : elles disparaissaient de leur
    // onglet et le menu « Compétence » plantait en les rouvrant.
    final quests = <Quest>[];
    for (final quest in state.quests) {
      if (quest.category.id != categoryId) {
        quests.add(quest);
        continue;
      }
      if (fallback == null) {
        // Plus aucune compétence : les quêtes n'ont nulle part où aller.
        NotificationService.cancelReminder(quest.id);
        _questTimers.remove(quest.id)?.cancel();
        _questTimerEnds.remove(quest.id);
        _distanceSessions.remove(quest.id)?.cancel();
        continue;
      }
      quests.add(quest.copyWith(category: fallback));
    }

    state = state.copyWith(
      categories: remaining,
      skills: state.skills.where((s) => s.category.id != categoryId).toList(),
      quests: quests,
    );
    _saveAllToHive();
  }

  void renameCategory(String categoryId, String newLabel) {
    state = state.copyWith(
        categories: state.categories
            .map((c) => c.id == categoryId
                ? SkillCategory(id: c.id, label: newLabel, iconName: c.iconName)
                : c)
            .toList(),
        skills: state.skills.map((s) {
          if (s.category.id == categoryId) {
            return Skill(
              category: SkillCategory(
                  id: s.category.id,
                  label: newLabel,
                  iconName: s.category.iconName),
              xp: s.xp,
              level: s.level,
              xpHistory: List.from(s.xpHistory),
            );
          }
          return s;
        }).toList());
    _saveAllToHive();
  }

  String exportData() {
    final raw = OfflineManager.getData('game_data');
    if (raw is Map<String, dynamic>) {
      return jsonEncode(migrateData(raw));
    }
    return jsonEncode(raw);
  }

  void importData(String jsonString) {
    final migrated = normalizeImportedGameData(jsonString);
    final parsedState = _withShopCatalog(GameState.fromJson(migrated));

    // L'ancien état disparaît : ses rappels, ses minuteurs et son suivi GPS
    // ne doivent pas continuer à tourner.
    for (final quest in state.quests) {
      NotificationService.cancelReminder(quest.id);
    }
    for (final bet in state.bets) {
      NotificationService.cancelReminder(bet.id);
    }
    for (final timer in _questTimers.values) {
      timer.cancel();
    }
    _questTimers.clear();
    _questTimerEnds.clear();
    for (final session in _distanceSessions.values) {
      session.cancel();
    }
    _distanceSessions.clear();

    OfflineManager.saveData('game_data', parsedState.toJson());
    state = parsedState;

    // Les rappels du fichier importé sont reprogrammés.
    for (final quest in state.quests) {
      final date = quest.reminderDate;
      if (date != null) {
        NotificationService.scheduleQuestReminder(
            quest.id, quest.title, date, _t);
      }
    }
    for (final bet in state.bets) {
      if (bet.status == BetStatus.active) {
        NotificationService.scheduleQuestReminder(
            bet.id, bet.title, bet.deadline, _t);
      }
    }
  }

  void updatePseudo(String newPseudo) {
    state = state.copyWith(user: state.user.copyWith(pseudo: newPseudo));
    _saveAllToHive();
  }

  // ====== RGPD / DONNÉES UTILISATEUR ======

  /// Exporte les données utilisateur dans un format JSON lisible pour le client.
  String exportReadableData() {
    final user = state.user;
    final export = <String, dynamic>{
      'export_date': DateTime.now().toIso8601String(),
      'application': 'Life RPG',
      'profil': {
        'pseudo': user.pseudo,
        'titre': user.displayTitle,
        'niveau': user.level,
        'xp_globale': user.globalXp,
        'pieces': user.coins,
        'serie': user.streak,
        'code_parrainage': user.referralCode,
      },
      'competences': state.skills
          .map((s) => {
                'categorie': s.category.label,
                'niveau': s.level,
                'xp': s.xp,
                'historique_xp': s.xpHistory,
              })
          .toList(),
      'quetes': state.quests
          .map((q) => {
                'titre': q.title,
                'description': q.description,
                'difficulte': q.difficulty.name,
                'frequence': q.frequency.name,
                'statut': q.status.name,
                'categorie': q.category.label,
                'recompense_xp': q.xpRewardValue,
                'date_creation': q.createdAt.toIso8601String(),
                'derniere_completion': q.lastCompletedDate?.toIso8601String(),
              })
          .toList(),
      'recompenses': state.rewards
          .map((r) => {
                'titre': r.title,
                'description': r.description,
              })
          .toList(),
      'paris': state.bets
          .map((b) => {
                'titre': b.title,
                'statut': b.status.name,
                'recompense_xp': b.rewardXp,
                'penalite_xp': b.penaltyXp,
                'date_echeance': b.deadline.toIso8601String(),
              })
          .toList(),
      'journal_soiree': state.eveningLog
          .map((e) => {
                'date': e.date.toIso8601String(),
                'texte': e.text,
                'humeur': e.mood,
                'recompense_pieces': e.coinReward,
              })
          .toList(),
      'badges': state.availableBadges
          .where((b) => user.badgeIds.contains(b.id))
          .map((b) => {
                'titre': b.title,
                'description': b.description,
              })
          .toList(),
      'personnalisation': {
        'parties_equipees': user.characterParts,
        'parties_debloquees': user.unlockedCharacterParts,
      },
      'parametres': {
        'volume_sonore': user.soundVolume,
        'niveau_haptique': user.hapticLevel,
        'multiplicateur_xp': user.xpMultiplier,
      },
      'compte': {
        'id_utilisateur': user.uid,
        'compte_lie': state.isAccountLinked,
      },
    };
    return const JsonEncoder.withIndent('  ').convert(export);
  }

  /// Supprime toutes les données utilisateur (locale + serveur).
  /// Retourne null si succès, sinon le message d'erreur.
  Future<String?> deleteAllUserData({required String password}) async {
    try {
      // Supprimer les données du serveur
      final res = await ServerService.deleteUserData(password: password);
      if (res == null) {
        return 'deleteDataServerError';
      }
      final errorMsg = res['error'];
      if (errorMsg != null) {
        return errorMsg is Map
            ? (errorMsg['message']?.toString() ?? 'error')
            : errorMsg.toString();
      }

      // Annuler minuteries, capteurs, chat temps réel et clés de chiffrement
      _saveTimer?.cancel();
      _statsPushTimer?.cancel();
      _lastPushedStats = null;
      _lastStatsPushAt = null;
      for (final timer in _questTimers.values) {
        timer.cancel();
      }
      _questTimers.clear();
      _questTimerEnds.clear();
      for (final session in _distanceSessions.values) {
        session.cancel();
      }
      _distanceSessions.clear();
      for (final q in state.quests) {
        await NotificationService.cancelReminder(q.id);
      }
      for (final b in state.bets) {
        await NotificationService.cancelReminder('bet_${b.id}');
      }
      for (final g in state.myGuilds) {
        await ServerService.clearGuildEncryptionKey(g.id);
      }
      _activeGuildId = null;
      ChatService.disconnect();

      // Supprimer les données locales
      await OfflineManager.deleteData('game_data');
      await OfflineManager.deleteData('game_data_backup');
      await OfflineManager.deleteData('server_registered');
      await OfflineManager.deleteData('applied_server_rewards');
      await OfflineManager.deleteData('notif_permission_asked');
      await ServerService.clearUserPassword();
      ServerService.resetRegistrationCache();
      _lastWidgetFingerprint = null;

      // Réinitialiser l'état et forcer la sauvegarde + la mise à jour des widgets
      state = _buildDefaultState();
      _saveAllToHive(force: true);
      return null;
    } catch (e) {
      debugPrint('deleteAllUserData: $e');
      return 'deleteDataUnexpectedError';
    }
  }

  // ====== PARRAINAGE & SERVEUR ======

  static const int referrerRewardCoins = 250;
  static const int referrerRewardFreezeDays = 3;
  static const int referrerRewardXp = 300;
  static const int refereeRewardCoins = 100;
  static const int refereeRewardXp = 100;

  static const String _codeCharset = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  /// Garantit que l'utilisateur possède un code de parrainage unique.
  String ensureReferralCode() {
    var code = state.user.referralCode;
    if (code.isEmpty) {
      final rnd = Random();
      code = List.generate(
        8,
        (_) => _codeCharset[rnd.nextInt(_codeCharset.length)],
      ).join();
      state = state.copyWith(user: state.user.copyWith(referralCode: code));
      _saveAllToHive();
    }
    return code;
  }

  Future<void> checkAccountLinkStatus() async {
    final status = await ServerService.getSyncStatus();
    if (status != null) {
      final linked = status['linked'] == true;
      if (state.isAccountLinked != linked) {
        state = state.copyWith(isAccountLinked: linked, guildOffline: !linked);
        _saveAllToHive();
      }
    }
  }

  /// Synchronisation au lancement : enregistre l'app + ping + applique les
  /// récompenses de parrainage en attente + synchronise les données de compte.
  /// Retourne true si la synchronisation serveur a réussi.
  Future<bool> syncWithServer(
      {String mode = 'merge',
      bool silent = false,
      String? passwordOverride}) async {
    try {
      final code = ensureReferralCode();
      if (!await ServerService.isRegistered()) {
        final reg = await ServerService.register(code);
        if (reg == null) {
          if (!silent) {
            await NotificationService.showFeedback(
                'Sync', _t.notif('syncRegisterFail'));
          }
          state = state.copyWith(guildOffline: true);
          return false;
        }
        _adoptServerReferralCode(reg['referral_code']);
      }
      final res = await ServerService.ping();
      if (res == null) {
        if (!silent) {
          await NotificationService.showFeedback(
              'Sync', _t.notif('syncUnreachable'));
        }
        state = state.copyWith(guildOffline: true);
        return false;
      }
      _adoptServerReferralCode(res['referral_code']);
      final rewards = res['pending_rewards'];
      if (rewards is List && rewards.isNotEmpty) {
        await _applyServerRewards(rewards);
      }
      await checkAccountLinkStatus();
      if (!state.isAccountLinked) {
        state = state.copyWith(guildOffline: true);
      }

      // Récupérer le mot de passe stocké pour le chiffrement E2E
      // (ou celui saisi manuellement dans l'écran de synchronisation).
      final password = passwordOverride ?? await ServerService.getUserPassword();
      return await _syncAccountData(mode, password: password, silent: silent);
    } catch (e) {
      debugPrint('syncWithServer : $e');
      if (!silent) {
        await NotificationService.showFeedback('Sync', _t.notif('syncError'));
      }
      return false;
    }
  }

  Future<bool> _syncAccountData(String mode,
      {String? password, bool silent = false}) async {
    try {
      final hasPassword = password != null && password.isNotEmpty;
      final isFreshInstall = state.quests.isEmpty &&
          state.user.globalXp == 0 &&
          state.skills.every((s) => s.xp == 0);

      // Nouvel appareil : le serveur conserve le blob chiffré complet. On le
      // récupère avant de pousser pour ne pas écraser une sauvegarde existante.
      if (hasPassword && isFreshInstall) {
        final pull = await ServerService.syncData(
          const <String, dynamic>{},
          mode: 'pull',
          password: password,
        );
        if (pull != null && pull['encrypted'] == true) {
          final remote =
              await ServerService.decryptSyncResponse(pull, password);
          if (remote != null &&
              remote['quests'] is List &&
              (remote['quests'] as List).isNotEmpty) {
            final linked = state.isAccountLinked;
            state = _withShopCatalog(GameState.fromJson(migrateData(remote)))
                .copyWith(isAccountLinked: linked);
            _saveAllToHive(force: true);
            if (!silent) {
              await NotificationService.showFeedback(
                  'Sync', _t.notif('syncRestored'));
            }
            return true;
          }
        }
      }

      final publicStats = _publicStatsMap();
      // Chiffré : le blob contient tout l'état (quêtes, compétences, journal…).
      // Non chiffré : on n'envoie que les statistiques publiques (vie privée).
      final localData = hasPassword
          ? <String, dynamic>{...state.toJson(), ...publicStats}
          : publicStats;
      final res = await ServerService.syncData(localData,
          mode: mode, password: password);
      if (res == null) {
        if (!silent) {
          await NotificationService.showFeedback(
              'Sync', _t.notif('syncUnreachable'));
        }
        return false;
      }
      // Déchiffrer la réponse si chiffrement E2E utilisé
      Map<String, dynamic>? data;
      if (password != null && password.isNotEmpty) {
        final serverData =
            await ServerService.decryptSyncResponse(res, password);
        if (serverData != null) {
          data = serverData;
        } else {
          // Decryption failed - password may have changed on web
          debugPrint(
              '_syncAccountData: decryption failed, password may have changed on web');
          if (!silent) {
            await NotificationService.showFeedback(
                'Sync', _t.notif('syncPasswordChanged'));
          }
          return false;
        }
      } else if (res['data'] is Map) {
        // Non-encrypted fallback
        data = Map<String, dynamic>.from(res['data'] as Map);
      }

      if (data != null) {
        // Max-merge : garder le maximum entre local et serveur
        _mergeMaxUserStats(data);
        _saveAllToHive();
        return true;
      } else {
        // Ni données chiffrées ni fallback : réponse inattendue / erreur
        if (!silent) {
          await NotificationService.showFeedback('Sync', _t.notif('syncError'));
        }
        return false;
      }
    } catch (e) {
      debugPrint('_syncAccountData : $e');
      if (!silent) {
        await NotificationService.showFeedback('Sync', _t.notif('syncError'));
      }
      return false;
    }
  }

  /// Le code affiché doit toujours correspondre à celui connu du serveur,
  /// sinon les amis qui le saisissent recevraient « invalid ».
  void _adoptServerReferralCode(dynamic serverCode) {
    if (serverCode is String &&
        serverCode.isNotEmpty &&
        serverCode != state.user.referralCode) {
      state = state.copyWith(
        user: state.user.copyWith(referralCode: serverCode),
      );
      _saveAllToHive();
    }
  }

  /// Format d'un code de parrainage : 6 à 10 caractères A-Z ou 2-9.
  bool _isValidReferralCode(String code) =>
      RegExp(r'^[A-Z2-9]{6,10}$').hasMatch(code);

  /// Applique la récompense du filleul, une seule fois.
  void _grantRefereeReward(String code) {
    final newXp = state.user.globalXp + refereeRewardXp;
    state = state.copyWith(
      user: state.user.copyWith(
        coins: state.user.coins + refereeRewardCoins,
        globalXp: newXp,
        level: _calculateLevel(newXp),
        referredBy: code,
        referralSubmitted: true,
      ),
    );
    NotificationService.showFeedback(
      _t.notif('referralTitle'),
      _t.notif('referralBody', {
        'coins': refereeRewardCoins,
        'xp': refereeRewardXp,
      }),
    );
    _saveAllToHive();
  }

  /// Soumet le code d'un ami. Renvoie un statut pour l'écran :
  /// 'ok' | 'self' | 'already' | 'invalid' | 'offline'.
  Future<String> submitReferral(String entered) async {
    final code = entered.trim().toUpperCase();
    var myCode = ensureReferralCode();
    if (!_isValidReferralCode(code)) return 'invalid';
    if (state.user.referralSubmitted) return 'already';
    if (code == myCode) return 'self';

    try {
      // S'assure que l'appareil est connu du serveur avant d'envoyer le code :
      // sans ça, une ancienne version (ou une inscription échouée) recevait
      // « invalid » pour un code pourtant valide.
      if (!await ServerService.isRegistered()) {
        final reg = await ServerService.register(myCode);
        if (reg == null) return 'offline';
        _adoptServerReferralCode(reg['referral_code']);
        myCode = ensureReferralCode();
        if (code == myCode) return 'self';
      }
      final res = await ServerService.submitReferral(code);
      if (res == null) return 'offline';
      final serverCode = res['referral_code'];
      if (serverCode is String && serverCode.isNotEmpty) {
        _adoptServerReferralCode(serverCode);
      }
      final status = res['status'];
      if (status == 'ok') {
        _grantRefereeReward(code);
        return 'ok';
      }
      if (status == 'already') {
        // Réponse précédente perdue (timeout, fermeture de l'app) : le serveur
        // connaît déjà ce parrain, on récupère la récompense du filleul.
        final referredBy = res['referred_by'];
        if (!state.user.referralSubmitted &&
            referredBy is String &&
            referredBy.toUpperCase() == code) {
          _grantRefereeReward(code);
          return 'ok';
        }
        return 'already';
      }
      return status is String ? status : 'invalid';
    } catch (e) {
      debugPrint('submitReferral : $e');
      return 'offline';
    }
  }

  Future<void> _applyServerRewards(List<dynamic> rewards) async {
    final applied = _appliedRewardIds();
    var coins = state.user.coins;
    var freeze = state.user.streakFreezeDaysLeft;
    var xp = state.user.globalXp;
    var totalCoinsGain = 0;
    var totalFreezeGain = 0;
    var totalXpGain = 0;
    final newlyApplied = <String>[];
    var rewarded = false;

    for (final raw in rewards) {
      if (raw is! Map) continue;
      final id = raw['reward_id'] ?? raw['id'];
      if (id == null) continue;
      final idStr = id.toString();
      if (applied.contains(idStr) || newlyApplied.contains(idStr)) continue;

      final coinsGain = (raw['coins'] as num?)?.toInt() ?? 0;
      final freezeGain = (raw['freeze_days'] as num?)?.toInt() ?? 0;
      final xpGain = (raw['xp'] as num?)?.toInt() ?? 0;

      coins = max(0, coins + coinsGain);
      freeze = max(0, freeze + freezeGain);
      xp = max(0, xp + xpGain);
      totalCoinsGain += coinsGain;
      totalFreezeGain += freezeGain;
      totalXpGain += xpGain;
      newlyApplied.add(idStr);
      rewarded = true;
    }

    if (!rewarded) return;

    state = state.copyWith(
      user: state.user.copyWith(
        coins: coins,
        streakFreezeDaysLeft: freeze,
        globalXp: xp,
        level: _calculateLevel(xp),
      ),
    );
    NotificationService.showFeedback(
      _t.notif('referralRewardTitle'),
      _t.notif('referralRewardBody', {
        'coins': totalCoinsGain,
        'days': totalFreezeGain,
        'xp': totalXpGain,
      }),
    );
    await OfflineManager.saveData(
        'applied_server_rewards', [...applied, ...newlyApplied]);
    _saveAllToHive();
  }

  List<String> _appliedRewardIds() {
    final saved = OfflineManager.getData('applied_server_rewards');
    if (saved is List) {
      return saved.map((e) => e.toString()).toList();
    }
    return const [];
  }

  /// Coche ou décoche une quête. Rend `true` si l'état a vraiment changé.
  ///
  /// [skipCooldown] saute le délai anti-triche de 3 minutes après la création.
  /// La validation automatique l'utilise : le capteur est la preuve, et sans
  /// ça la quête affichait « validée » sans être cochée ni donner d'XP.
  bool toggleQuestStatus(String questId, {bool skipCooldown = false}) {
    final questIndex = state.quests.indexWhere((q) => q.id == questId);
    if (questIndex == -1) return false;

    final quest = state.quests[questIndex];
    final isNowCompleted = quest.status != QuestStatus.completed;

    if (isNowCompleted &&
        !skipCooldown &&
        DateTime.now().difference(quest.createdAt).inMinutes < 3) {
      NotificationService.showFeedback(
          _t.notif('tooEarlyTitle'), _t.notif('tooEarlyBody'));
      return false;
    }
    // Quête cochée à la main : le suivi GPS en cours devient inutile.
    if (isNowCompleted) {
      _distanceSessions.remove(questId)?.cancel();
    }

    final updatedQuest = quest.copyWith(
      status: isNowCompleted ? QuestStatus.completed : QuestStatus.todo,
      lastCompletedDate: isNowCompleted ? DateTime.now() : null,
      clearLastCompletedDate: !isNowCompleted,
    );

    final updatedQuests = List<Quest>.from(state.quests);
    updatedQuests[questIndex] = updatedQuest;

    final bonus = levelBonusFactor(state.user.level);
    final multiplier = _activeXpMultiplier;
    final xpAdjustment = isNowCompleted
        ? (quest.xpRewardValue * multiplier * bonus).round()
        : -(quest.xpRewardValue * multiplier * bonus).round();
    final newGlobalXp = max(0, state.user.globalXp + xpAdjustment);

    final updatedSkills = List<Skill>.from(state.skills);
    final skillIndex =
        updatedSkills.indexWhere((s) => s.category.id == quest.category.id);
    if (skillIndex != -1) {
      final skill = updatedSkills[skillIndex];
      final newSkillXp = max(0, skill.xp + xpAdjustment);
      updatedSkills[skillIndex] = skill.copyWith(
        xp: newSkillXp,
        level: _calculateLevel(newSkillXp),
        xpHistory: _trimHistory(skill.xpHistory, xpAdjustment),
      );
    }

    if (isNowCompleted) {
      if (state.user.soundVolume > 0 || state.user.hapticLevel > 0) {
        AudioService.playSuccess(
            volume: state.user.soundVolume,
            hapticLevel: state.user.hapticLevel);
      }
      addCoins(quest.xpRewardValue ~/ 10 + 1, save: false);
      addLootBoxProgress(save: false);
      state = _refreshWeeklyChest(state);
      if (!state.weeklyChestClaimed) {
        state = state.copyWith(
          weeklyChestProgress:
              min(weeklyChestTarget, state.weeklyChestProgress + 1),
        );
      }
      state = state.copyWith(celebrationPending: true);
      NotificationService.showFeedback(
        _t.notif('questDoneTitle'),
        _t.notif('questDoneBody', {
          'title': quest.title,
          'xp': xpAdjustment,
        }),
      );
      // Cancel scheduled reminder for this quest
      NotificationService.cancelReminder(questId);
    } else {
      final coinsReward = quest.xpRewardValue ~/ 10 + 1;
      addCoins(-coinsReward, save: false);
      removeLootBoxProgress(save: false);
      final lastDone = quest.lastCompletedDate;
      state = _refreshWeeklyChest(state);
      if (!state.weeklyChestClaimed &&
          lastDone != null &&
          !dateOnly(lastDone, dayEndHour: _dayEndHour)
              .isBefore(_currentWeekStart)) {
        state = state.copyWith(
          weeklyChestProgress: max(0, state.weeklyChestProgress - 1),
        );
      }
    }

    state = state.copyWith(
      user: state.user
          .copyWith(globalXp: newGlobalXp, level: _calculateLevel(newGlobalXp)),
      quests: updatedQuests,
      skills: updatedSkills,
    );
    if (xpAdjustment > 0) _addWeeklyXp(xpAdjustment);
    if (isNowCompleted) _updateDailyCombo(updatedQuests);
    checkBets();
    checkBadges();
    _checkCharacterPartUnlocks();
    // Une étape cochée peut terminer son objectif.
    if (isNowCompleted) _completeGoalIfDone(updatedQuest);
    _saveAllToHive();
    return true;
  }

  /// Valide l'objectif quand sa dernière étape est cochée.
  ///
  /// On ne rouvre jamais l'objectif tout seul : décocher une étape ne doit pas
  /// retirer un objectif coché à la main par l'utilisateur.
  void _completeGoalIfDone(Quest step) {
    final goalId = step.parentId;
    if (goalId == null) return;
    final goal = _questById(goalId);
    if (goal == null || goal.status == QuestStatus.completed) return;
    final steps = state.stepsOf(goalId);
    if (steps.isEmpty) return;
    if (!steps.every((s) => s.status == QuestStatus.completed)) return;
    // skipCooldown : le travail a été fait sur les étapes, pas à l'instant.
    toggleQuestStatus(goal.id, skipCooldown: true);

    // Petit bonus : un objectif fini en entier rapporte des pièces.
    const bonusCoins = 25;
    addCoins(bonusCoins, save: false);
    NotificationService.showFeedback(
      _t.goalBonusTitle,
      _t.goalBonus(bonusCoins),
    );
    _saveAllToHive();
  }

  /// Remet une quête supprimée à sa place (bouton « Annuler »).
  void restoreQuest(Quest quest, int index) {
    final items = List<Quest>.from(state.quests);
    items.insert(index.clamp(0, items.length), quest);
    state = state.copyWith(quests: items);
    _saveAllToHive();
    if (quest.reminderDate != null) {
      NotificationService.scheduleQuestReminder(
        quest.id,
        quest.title,
        quest.reminderDate!,
        _t,
      );
    }
  }

  /// Annule un pari en cours : aucun XP n'est retiré.
  void cancelBet(String betId) {
    NotificationService.cancelReminder(betId);
    state = state.copyWith(
      bets: state.bets.where((b) => b.id != betId).toList(),
    );
    _saveAllToHive();
  }

  /// Efface les données locales et repart d'un état neuf.
  void resetLocalData() {
    for (final quest in state.quests) {
      NotificationService.cancelReminder(quest.id);
    }
    for (final bet in state.bets) {
      NotificationService.cancelReminder(bet.id);
    }
    for (final timer in _questTimers.values) {
      timer.cancel();
    }
    _questTimers.clear();
    _questTimerEnds.clear();
    for (final session in _distanceSessions.values) {
      session.cancel();
    }
    _distanceSessions.clear();
    state = _buildDefaultState();
    _saveAllToHive();
  }

  void deleteQuest(String questId) {
    NotificationService.cancelReminder(questId);
    // Sans ça, un suivi GPS ou un minuteur continuait de tourner pour une quête
    // qui n'existe plus (batterie, état fantôme).
    cancelQuestTimer(questId);
    _distanceSessions.remove(questId)?.cancel();
    state = state.copyWith(
      quests: state.quests
          .where((q) => q.id != questId)
          // Les étapes restent, comme quêtes normales : supprimer l'objectif
          // ne doit pas effacer le travail déjà fait.
          .map((q) => q.parentId == questId ? q.copyWith(clearParent: true) : q)
          .toList(),
    );
    _saveAllToHive();
  }

  void updateQuest(Quest updatedQuest) {
    final currentQuests = List<Quest>.from(state.quests);
    final questIndex = currentQuests.indexWhere((q) => q.id == updatedQuest.id);
    if (questIndex != -1) {
      final previous = currentQuests[questIndex];
      // Changer de type de vérification ou d'objectif rend la session GPS en
      // cours inutile : on l'arrête au lieu de la laisser tourner.
      if (previous.verification != updatedQuest.verification ||
          previous.verifyTarget != updatedQuest.verifyTarget) {
        _distanceSessions.remove(updatedQuest.id)?.cancel();
      }
      currentQuests[questIndex] = updatedQuest;
      state = state.copyWith(quests: currentQuests);
      _saveAllToHive();
      NotificationService.cancelReminder(updatedQuest.id);
      if (updatedQuest.reminderDate != null) {
        NotificationService.scheduleQuestReminder(
          updatedQuest.id,
          updatedQuest.title,
          updatedQuest.reminderDate!,
          _t,
        );
      }
    }
  }

  void addQuest(Quest quest) {
    state = state.copyWith(quests: [quest, ...state.quests]);
    _saveAllToHive();
    if (quest.reminderDate != null) {
      NotificationService.scheduleQuestReminder(
        quest.id,
        quest.title,
        quest.reminderDate!,
        _t,
      );
    }
  }

  /// Fin du minuteur en cours d'une quête, ou `null`.
  DateTime? questTimerEndsAt(String questId) => _questTimerEnds[questId];

  /// Vrai si au moins un minuteur tourne (pour rafraîchir l'affichage).
  bool get hasActiveQuestTimers => _questTimerEnds.isNotEmpty;

  /// Démarre un minuteur facultatif : la quête se valide seule à la fin.
  /// Rien n'est bloquant : l'utilisateur peut annuler à tout moment.
  void startQuestTimer(String questId, int minutes) {
    cancelQuestTimer(questId);
    if (minutes <= 0 || !state.quests.any((q) => q.id == questId)) return;
    final delay = Duration(minutes: minutes);
    _questTimerEnds[questId] = DateTime.now().add(delay);
    _questTimers[questId] = Timer(delay, () {
      if (!ref.mounted) return;
      _questTimers.remove(questId);
      _questTimerEnds.remove(questId);
      final quest = state.quests.where((q) => q.id == questId).toList();
      if (quest.isNotEmpty && quest.first.status != QuestStatus.completed) {
        toggleQuestStatus(questId, skipCooldown: true);
        NotificationService.showFeedback(
          _t.notif('timerTitle'),
          _t.notif('timerBody', {'title': quest.first.title}),
        );
      }
      state = state.copyWith();
    });
    state = state.copyWith();
  }

  void cancelQuestTimer(String questId) {
    _questTimers.remove(questId)?.cancel();
    _questTimerEnds.remove(questId);
    state = state.copyWith();
  }

  // ====== VALIDATION AUTOMATIQUE (facultative) ======

  /// Quête du journal, ou `null`.
  Quest? _questById(String questId) {
    for (final quest in state.quests) {
      if (quest.id == questId) return quest;
    }
    return null;
  }

  /// Vrai si une session GPS tourne (pour rafraîchir l'affichage).
  bool get hasActiveDistanceSession => _distanceSessions.isNotEmpty;

  /// Mètres parcourus depuis le début de la session GPS de [questId].
  double distanceProgress(String questId) =>
      _distanceSessions[questId]?.meters ?? 0;

  bool hasDistanceSession(String questId) =>
      _distanceSessions.containsKey(questId);

  /// Contrôle une quête avec son capteur.
  ///
  /// L'autorisation n'est demandée qu'ici, quand l'utilisateur agit, jamais au
  /// démarrage. Rien n'est bloquant : la validation manuelle reste possible.
  Future<VerifyOutcome> verifyQuest(
    String questId, {
    bool requestPermission = true,
  }) async {
    final quest = _questById(questId);
    if (quest == null || quest.verification == QuestVerification.none) {
      return const VerifyOutcome(VerifyResult.unavailable);
    }
    if (quest.status == QuestStatus.completed) {
      return VerifyOutcome(
        VerifyResult.done,
        current: quest.verifyTarget,
        target: quest.verifyTarget,
      );
    }
    if (quest.verification == QuestVerification.distance) {
      return _startDistanceSession(quest, requestPermission: requestPermission);
    }
    final outcome = await AutoVerifyService.check(
      quest,
      requestPermission: requestPermission,
    );
    if (outcome.isDone) _completeVerifiedQuest(quest);
    return outcome;
  }

  /// Termine une quête dont le capteur a atteint la cible.
  ///
  /// Le retour de [toggleQuestStatus] sert de garde : sinon on annonçait
  /// « quête validée » alors que rien n'avait été coché. Le message vient de
  /// [toggleQuestStatus] lui-même (il contient l'XP gagné), donc plus de
  /// doublon.
  void _completeVerifiedQuest(Quest quest) {
    final fresh = _questById(quest.id);
    if (fresh == null || fresh.status == QuestStatus.completed) return;
    toggleQuestStatus(fresh.id, skipCooldown: true);
  }

  Future<VerifyOutcome> _startDistanceSession(
    Quest quest, {
    required bool requestPermission,
  }) async {
    _distanceSessions.remove(quest.id)?.cancel();
    final session = DistanceSession(
      questId: quest.id,
      targetMeters: quest.verifyTarget,
      onUpdate: (_) => state = state.copyWith(),
      onReached: (done) {
        _distanceSessions.remove(done.questId);
        _completeVerifiedQuest(quest);
      },
    );
    _distanceSessions[quest.id] = session;
    final outcome = await session.start(requestPermission: requestPermission);
    if (!session.isActive) _distanceSessions.remove(quest.id);
    state = state.copyWith();
    return outcome;
  }

  void stopDistanceSession(String questId) {
    _distanceSessions.remove(questId)?.cancel();
    state = state.copyWith();
  }

  /// Contrôle silencieux de toutes les quêtes à capteur.
  ///
  /// Aucune fenêtre et aucune autorisation demandée : utile au lancement.
  /// Limité à une passe toutes les 10 minutes, sauf [force] (retour dans l'app).
  Future<void> runAutoVerifications({bool force = false}) async {
    if (_autoVerifyRunning) return;
    final last = _lastAutoVerifyAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 10)) {
      return;
    }
    _lastAutoVerifyAt = DateTime.now();
    final targets = state.quests
        .where((q) =>
            q.verification != QuestVerification.none &&
            q.verification != QuestVerification.distance &&
            q.status != QuestStatus.completed &&
            q.verifyTarget > 0)
        .take(12)
        .toList();
    _autoVerifyRunning = true;
    try {
      for (final quest in targets) {
        await verifyQuest(quest.id, requestPermission: false);
      }
    } finally {
      _autoVerifyRunning = false;
    }
  }

  int _calculateLevel(int xp) => calculateLevelFromXp(xp);

  Future<void> joinGuild(String guildId) async {
    final res = await ServerService.joinGuild(guildId);
    if (res == null) {
      NotificationService.showFeedback(_t.error, _t.notif('guildJoinFail'));
      return;
    }
    final errorMsg =
        res['error'] is Map ? res['error']['message'] : res['error'];
    if (errorMsg != null) {
      NotificationService.showFeedback(_t.error, errorMsg.toString());
      return;
    }
    final message = res['message'] as String? ?? '';
    if (message.contains('rejoint') || message.contains('Candidature')) {
      await _refreshMyGuilds();
      NotificationService.showFeedback(_t.success, message);
    } else {
      NotificationService.showFeedback(
        _t.notif('infoTitle'),
        message.isNotEmpty ? message : _t.notif('guildActionDone'),
      );
    }
  }

  Future<void> leaveGuild({bool showLog = true}) async {
    final guild = state.currentGuild;
    if (guild == null) return;
    final guildId = guild.id;
    final res = await ServerService.leaveGuild(guildId, showLog: showLog);
    if (res == null) {
      NotificationService.showFeedback(_t.error, _t.notif('guildLeaveFail'));
      return;
    }
    final errorMsg = _serverErrorMessage(res);
    if (errorMsg != null) {
      NotificationService.showFeedback(_t.error, errorMsg);
      return;
    }
    // Handle encryption key rotation from server
    final newKey = res['encryption_key'] as String?;
    // Clear all guild keys locally when leaving; the new key is available only to remaining members.
    await ServerService.clearGuildEncryptionKey(guildId);
    debugPrint('leaveGuild: encryption keys cleared from secure storage');
    if (newKey != null) {
      debugPrint('leaveGuild: server rotated the guild encryption key');
    }
    // On ne vide que la guilde quittée : l'utilisateur peut en avoir d'autres.
    state = state.copyWith(
      clearCurrentGuild: true,
      guildMembers: [],
      guildQuests: [],
      guildLogs: [],
      guildMessages: [],
      myGuilds: state.myGuilds.where((g) => g.id != guildId).toList(),
    );
    ChatService.leaveCurrentRoom();
    await _refreshMyGuilds();
    NotificationService.showFeedback(
        _t.notif('guildTitle'), _t.notif('guildLeft'));
  }

  Future<bool> createGuild(
    String name,
    String description,
    String tag, {
    GuildJoinType joinType = GuildJoinType.open,
    int minLevel = 0,
    int maxMembers = 50,
    String? logoUrl,
  }) async {
    final res = await ServerService.createGuild(
      name: name,
      description: description,
      joinType: joinType,
      minLevel: minLevel,
      maxMembers: maxMembers,
      logoUrl: logoUrl,
    );
    if (res == null) {
      NotificationService.showFeedback(_t.error, _t.notif('guildCreateFail'));
      return false;
    }
    final errorMsg =
        res['error'] is Map ? res['error']['message'] : res['error'];
    if (errorMsg != null) {
      NotificationService.showFeedback(_t.error, errorMsg.toString());
      return false;
    }
    await _refreshMyGuilds();
    NotificationService.showFeedback(_t.success, _t.notif('guildCreated'));
    return true;
  }

  // ====== GUILDES - RAFRAÎCHISSEMENT ======

  Future<void> loadMyGuilds() async {
    await _refreshMyGuilds();
  }

  Future<void> loadAvailableGuilds() async {
    final availableGuilds = await ServerService.getGuilds();
    if (availableGuilds != null) {
      final guilds = availableGuilds.map((g) => Guild.fromJson(g)).toList();
      state = state.copyWith(availableGuilds: guilds);
    }
  }

  /// Ferme la vue de guilde active pour revenir à la liste des guilde : c'est
  /// depuis cette liste qu'on change de guilde (plusieurs guildes possibles).
  void closeGuild() {
    if (state.currentGuild == null) return;
    ChatService.leaveCurrentRoom();
    _activeGuildId = null;
    state = state.copyWith(
      clearCurrentGuild: true,
      guildMembers: [],
      guildQuests: [],
      guildLogs: [],
      guildMessages: [],
    );
    _saveAllToHive(force: true);
  }

  void selectGuild(String guildId) {
    final guild = state.myGuilds.where((g) => g.id == guildId).firstOrNull;
    if (guild != null) {
      final switching = state.currentGuild?.id != guild.id;
      state = state.copyWith(
        currentGuild: guild,
        guildMessages: [],
        guildMembers: switching ? [] : state.guildMembers,
        guildQuests: switching ? [] : state.guildQuests,
        guildLogs: switching ? [] : state.guildLogs,
      );
      _saveAllToHive();
      _refreshGuildData(guildId);
      _connectChat(guild);
    }
  }

  Future<void> _connectChat(Guild guild) async {
    if (_connectingChat) {
      // Une connexion est déjà en cours : on rejouera celle-ci à la fin pour
      // que la dernière guilde choisie gagne toujours.
      _pendingChatGuild = guild;
      return;
    }
    _connectingChat = true;
    try {
      debugPrint('_connectChat: START guild=${guild.name} (id=${guild.id})');
      _activeGuildId = guild.id;
      debugPrint('_connectChat: calling getGuildChatKey for guild ${guild.id}');
      var res = await ServerService.getGuildChatKey(guild.id);
      var key = res?['key'] as String?;

      // Retry once if key fetch failed
      if (key == null) {
        debugPrint(
            '_connectChat: getGuildChatKey returned null, retrying once...');
        final retryRes = await ServerService.getGuildChatKey(guild.id);
        res = retryRes;
        key = retryRes?['key'] as String?;
        debugPrint('_connectChat: retry getGuildChatKey result: $key');
      }

      // Fallback: use secure storage cached encryption key if server fetch failed
      var encryptionKeys = <String>[];
      if (res != null && res['keys'] is List) {
        encryptionKeys = (res['keys'] as List).whereType<String>().toList();
      }
      if (key == null) {
        final cachedKeys = await ServerService.getGuildEncryptionKeys(guild.id);
        encryptionKeys = {...cachedKeys, ...encryptionKeys}.toList();
        key = cachedKeys.isNotEmpty
            ? cachedKeys.first
            : await ServerService.getGuildEncryptionKey(guild.id);
        if (key != null) {
          debugPrint(
              '_connectChat: using secure storage cached encryption key for guild ${guild.id}');
        } else {
          debugPrint(
              '_connectChat: WARNING - no encryption key available (server fetch failed and no secure storage cache)');
        }
      } else {
        if (!encryptionKeys.contains(key)) encryptionKeys.add(key);
        await ServerService.saveGuildEncryptionKeys(guild.id, encryptionKeys);
        debugPrint(
            '_connectChat: encryption keys cached in secure storage for guild ${guild.id}');
      }
      if (key != null && !encryptionKeys.contains(key)) encryptionKeys.add(key);

      debugPrint(
          '_connectChat: encryption key = ${key != null ? "SET (${key.length} chars)" : "NULL"}');
      // La guilde a pu être fermée ou changée pendant la requête de clé.
      if (state.currentGuild?.id != guild.id) return;
      debugPrint('_connectChat: calling ChatService.connect()');
      await ChatService.connect();
      debugPrint('_connectChat: ChatService.connect() returned');
      debugPrint('_connectChat: calling joinGuildRoom');
      await ChatService.joinGuildRoom(guild.id,
          encryptionKey: key, encryptionKeys: encryptionKeys);
      debugPrint('_connectChat: joinGuildRoom returned');

      // Bind socket reception handlers once per notifier (avoiding stale closures)
      if (!_chatSocketBound) {
        debugPrint(
            '_connectChat: _chatSocketBound=false, registering callbacks');
        ChatService.clearCallbacks();
        _chatSocketBound = true;

        ChatService.onHistory((data) {
          if (!ref.mounted) return;
          debugPrint(
              '_connectChat: onHistory callback fired, data keys: ${data.keys.toList()}');
          final list = (data['messages'] as List<dynamic>?) ?? [];
          debugPrint(
              '_connectChat: onHistory received ${list.length} raw messages');
          final messages = list
              .whereType<Map>()
              .map((m) => _chatMessageFromSocket(
                  Map<String, dynamic>.from(m), _activeGuildId ?? guild.id))
              .toList();
          debugPrint(
              '_connectChat: onHistory parsed ${messages.length} ChatMessages');
          state = state.copyWith(guildMessages: messages);
          debugPrint(
              '_connectChat: onHistory state updated with ${messages.length} messages');
        });

        ChatService.onMessage((data) {
          if (!ref.mounted) return;
          debugPrint(
              '_connectChat: onMessage callback fired, sender=${data['sender_name']}');
          final msg = _chatMessageFromSocket(data, _activeGuildId ?? guild.id);
          if (msg.room != 'guild_$_activeGuildId') {
            debugPrint(
                '_connectChat: onMessage room mismatch (msg.room=${msg.room}, expected=guild_$_activeGuildId), ignoring');
            return;
          }

          // Deduplication: if this message matches a temp message (same text & room), replace it
          // No timestamp comparison because server returns HH:mm (seconds=0) while temp has real seconds
          final messages = List<ChatMessage>.from(state.guildMessages);
          final tempIndex = messages.indexWhere((m) =>
              m.id.startsWith('temp_') &&
              m.text == msg.text &&
              m.room == msg.room);

          if (tempIndex != -1) {
            // Replace temp message with server message (which has the real ID and correct sender_name)
            messages[tempIndex] = msg;
            state = state.copyWith(guildMessages: messages);
            debugPrint('_connectChat: onMessage deduplicated temp message');
          } else {
            state = state.copyWith(guildMessages: [...messages, msg]);
            debugPrint(
                '_connectChat: onMessage added new message, total=${messages.length + 1}');
            // Show notification if message is from another user (not self)
            if (msg.senderId != state.user.uid) {
              NotificationService.showGuildMessageNotification(
                guildName: state.currentGuild?.name ?? 'Guilde',
                senderName: msg.senderName,
                message: msg.text,
                guildId: state.currentGuild?.id ?? '',
              );
            }
          }
        });

        // Handle message deletion
        ChatService.onDeleteMessage((data) {
          if (!ref.mounted) return;
          debugPrint('_connectChat: onDeleteMessage callback fired');
          if (data['id'] != null && data['sender_name'] != null) {
            final deletedId = data['id'].toString();
            final senderName = data['sender_name'].toString();
            final messages = List<ChatMessage>.from(state.guildMessages);
            final index = messages.indexWhere((m) => m.id == deletedId);
            if (index != -1) {
              // Replace with "deleted by mod" message
              messages[index] = ChatMessage(
                id: messages[index].id,
                senderId: messages[index].senderId,
                senderName: '$senderName (modéré)',
                text: 'Ce message a été supprimé par un modérateur',
                timestamp: messages[index].timestamp,
                deleted: true,
              );
              state = state.copyWith(guildMessages: messages);
            }
          }
        });

        ChatService.onChatError((msg) {
          if (!ref.mounted) return;
          debugPrint('_connectChat: onChatError: $msg');
          NotificationService.showFeedback("Chat", msg);
        });

        // Handle decryption failure - re-fetch guild encryption key and re-join
        ChatService.onDecryptionFailure(() {
          if (!ref.mounted) return;
          final guildId = _activeGuildId;
          if (guildId == null) return;
          debugPrint(
              '_connectChat: decryption failure detected, re-fetching guild key');
          _refreshGuildEncryptionKey(guildId);
        });
      } else {
        // Re-attach to the freshly selected guild's room
        debugPrint(
            '_connectChat: _chatSocketBound=true, clearing guildMessages and re-attaching');
        state = state.copyWith(guildMessages: []);
      }
      debugPrint('_connectChat: END');
    } catch (e, stack) {
      debugPrint('Failed to connect chat: $e\n$stack');
    } finally {
      _connectingChat = false;
      final pending = _pendingChatGuild;
      _pendingChatGuild = null;
      if (pending != null && state.currentGuild?.id == pending.id) {
        _connectChat(pending);
      }
    }
  }

  /// Re-fetch guild encryption key from server and update chat service
  Future<void> _refreshGuildEncryptionKey(String guildId) async {
    debugPrint('_refreshGuildEncryptionKey: START guild=$guildId');
    // Un historique de messages illisibles provoque plusieurs échecs à la
    // suite : sans délai, l'app dépassait la limite de 10 requêtes/minute du
    // serveur (erreur 429) et la clé ne se rafraîchissait plus.
    final now = DateTime.now();
    final last = _lastKeyRefreshAt[guildId];
    if (last != null && now.difference(last).inSeconds < 20) return;
    _lastKeyRefreshAt[guildId] = now;
    try {
      final res = await ServerService.getGuildChatKey(guildId);
      final key = res?['key'] as String?;
      if (key != null) {
        // Ignore a delayed response if the user has switched guilds meanwhile.
        if (_activeGuildId != guildId || state.currentGuild?.id != guildId) {
          return;
        }
        final keys = res?['keys'] is List
            ? (res!['keys'] as List).whereType<String>().toList()
            : <String>[];
        if (keys.isNotEmpty) {
          await ServerService.saveGuildEncryptionKeys(guildId, keys);
        } else {
          await ServerService.saveGuildEncryptionKey(guildId, key);
        }
        debugPrint(
            '_refreshGuildEncryptionKey: key refreshed and cached in secure storage');
        await ChatService.joinGuildRoom(guildId,
            encryptionKey: key, encryptionKeys: keys);
      } else {
        debugPrint(
            '_refreshGuildEncryptionKey: failed to fetch key from server');
      }
    } catch (e, stack) {
      debugPrint('_refreshGuildEncryptionKey: error $e\n$stack');
    }
  }

  Future<void> loadGuildMembers(String guildId) async {
    try {
      final membersData = await ServerService.getGuildMembers(guildId);
      if (membersData != null) {
        final membersJson = membersData['members'] as List<dynamic>?;
        if (membersJson != null) {
          final members = membersJson
              .map((m) => GuildMember.fromJson(m as Map<String, dynamic>))
              .toList();
          state = state.copyWith(guildMembers: members);
        }
      }
    } catch (e) {
      debugPrint('loadGuildMembers error: $e');
      NotificationService.showFeedback(_t.error, _t.notif('guildMembersFail'));
    }
  }

  Future<void> _refreshMyGuilds() async {
    // Les trois listes sont indépendantes : une seule attente au lieu de trois.
    final results = await Future.wait([
      ServerService.getMyGuilds(),
      ServerService.getGuilds(),
      ServerService.getMyInvitations(),
    ]);
    final myGuilds = results[0];
    final availableGuilds = results[1];
    final invitations = results[2];
    if (myGuilds != null) {
      final guilds = myGuilds.map((g) => Guild.fromJson(g)).toList();
      final previousId = state.currentGuild?.id;
      state = state.copyWith(myGuilds: guilds, guildOffline: false);
      if (guilds.isNotEmpty) {
        // Garde la guilde active si elle existe encore, sinon la première.
        // Un ancien identifiant (guilde quittée ou supprimée) ne doit pas
        // rester sélectionné.
        final guild = guilds.firstWhere(
          (g) => g.id == previousId,
          orElse: () => guilds.first,
        );
        if (previousId != guild.id) {
          // Nouvelle guilde active : vider les détails de l'ancienne.
          state = state.copyWith(
            currentGuild: guild,
            guildMembers: [],
            guildQuests: [],
            guildLogs: [],
            guildMessages: [],
          );
          ChatService.leaveCurrentRoom();
        }
        // (Re)connecte le chat si la socket est fermée ou si la guilde
        // active vient de changer.
        if (!ChatService.isConnected || previousId != guild.id) {
          _connectChat(guild);
        }
      } else if (previousId != null) {
        state = state.copyWith(
          clearCurrentGuild: true,
          guildMembers: [],
          guildQuests: [],
          guildLogs: [],
          guildMessages: [],
        );
        ChatService.leaveCurrentRoom();
      }
    } else {
      state = state.copyWith(guildOffline: true);
    }
    if (availableGuilds != null) {
      final guilds = availableGuilds.map((g) => Guild.fromJson(g)).toList();
      state = state.copyWith(availableGuilds: guilds);
    }
    if (invitations != null) {
      final invs = invitations.map((i) => GuildInvitation.fromJson(i)).toList();
      state = state.copyWith(guildInvitations: invs);
    }
    _saveAllToHive();
  }

  Future<void> _refreshGuildData(String guildId) async {
    final detail = await ServerService.getGuildDetail(guildId);
    if (detail == null) return;
    // L'utilisateur a pu changer de guilde pendant la requête.
    if (state.currentGuild?.id != guildId) return;
    final parsed = Guild.fromJson(detail);
    final existing = state.myGuilds.where((g) => g.id == guildId).firstOrNull ??
        state.currentGuild;
    // Le détail serveur ne contient pas my_role ni members : on garde les
    // informations déjà connues (rôle, membres, XP) au lieu de les effacer.
    final hasTotalXp =
        detail.containsKey('total_xp') || detail.containsKey('totalXp');
    final hasAvgLevel =
        detail.containsKey('avg_level') || detail.containsKey('avgLevel');
    final hasLevel = detail.containsKey('level');
    final guild = parsed.copyWith(
      myRole: parsed.myRole ?? existing?.myRole,
      members: parsed.members.isNotEmpty
          ? parsed.members
          : (existing?.members ?? const []),
      totalXp: hasTotalXp ? parsed.totalXp : (existing?.totalXp ?? 0),
      avgLevel: hasAvgLevel ? parsed.avgLevel : (existing?.avgLevel ?? 0.0),
      level: hasLevel ? parsed.level : (existing?.level ?? 1),
    );
    state = state.copyWith(
      currentGuild: guild,
      guildMembers: parsed.members.isNotEmpty
          ? parsed.members
          : state.guildMembers,
    );
    final updatedMyGuilds =
        state.myGuilds.map((g) => g.id == guildId ? guild : g).toList();
    state = state.copyWith(myGuilds: updatedMyGuilds);
    _saveAllToHive();
  }

  // ====== GUILDES - GESTION MEMBRES ======

  String? _serverErrorMessage(Map<String, dynamic>? res) {
    if (res == null) return null;
    final e = res['error'];
    if (e is Map) return e['message']?.toString();
    if (e is String) return e;
    return null;
  }

  /// Affiche un retour utilisateur basé sur la réponse serveur et retourne
  /// true si l'opération a réussi (pas d'erreur), false sinon.
  Future<bool> _notifyServerResult(
      Map<String, dynamic>? res, String defaultError) async {
    if (res == null) {
      NotificationService.showFeedback(_t.error, defaultError);
      return false;
    }
    final err = _serverErrorMessage(res);
    if (err != null) {
      NotificationService.showFeedback(_t.error, err);
      return false;
    }
    if (res['message'] != null) {
      NotificationService.showFeedback(_t.success, res['message']);
    }
    return true;
  }

  Future<void> kickMember(String guildId, String targetUid) async {
    final res = await ServerService.kickMember(guildId, targetUid);
    if (res != null &&
        await _notifyServerResult(res, _t.notif('guildKickFail'))) {
      // Handle encryption key rotation from server
      final newKey = res['encryption_key'] as String?;
      if (newKey != null) {
        if (_activeGuildId == guildId) {
          final keysRes = await ServerService.getGuildChatKey(guildId);
          final keys = keysRes?['keys'] is List
              ? (keysRes!['keys'] as List).whereType<String>().toList()
              : <String>[];
          if (!keys.contains(newKey)) keys.add(newKey);
          await ServerService.saveGuildEncryptionKeys(guildId, keys);
          await ChatService.joinGuildRoom(guildId,
              encryptionKey: newKey, encryptionKeys: keys);
        }
        debugPrint(
            'kickMember: encryption key rotated and cached in secure storage');
      }
      await _refreshGuildData(guildId);
    }
  }

  Future<void> promoteMember(String guildId, String targetUid) async {
    final res = await ServerService.promoteMember(guildId, targetUid);
    if (res != null &&
        await _notifyServerResult(res, _t.notif('guildPromoteFail'))) {
      // Handle encryption key rotation from server
      final newKey = res['encryption_key'] as String?;
      if (newKey != null) {
        if (_activeGuildId == guildId) {
          final keysRes = await ServerService.getGuildChatKey(guildId);
          final keys = keysRes?['keys'] is List
              ? (keysRes!['keys'] as List).whereType<String>().toList()
              : <String>[];
          if (!keys.contains(newKey)) keys.add(newKey);
          await ServerService.saveGuildEncryptionKeys(guildId, keys);
          await ChatService.joinGuildRoom(guildId,
              encryptionKey: newKey, encryptionKeys: keys);
        }
        debugPrint(
            'promoteMember: encryption key rotated and cached in secure storage');
      }
      await _refreshGuildData(guildId);
    }
  }

  Future<void> demoteMember(String guildId, String targetUid) async {
    final res = await ServerService.demoteMember(guildId, targetUid);
    if (res != null &&
        await _notifyServerResult(res, _t.notif('guildDemoteFail'))) {
      // Handle encryption key rotation from server
      final newKey = res['encryption_key'] as String?;
      if (newKey != null) {
        if (_activeGuildId == guildId) {
          final keysRes = await ServerService.getGuildChatKey(guildId);
          final keys = keysRes?['keys'] is List
              ? (keysRes!['keys'] as List).whereType<String>().toList()
              : <String>[];
          if (!keys.contains(newKey)) keys.add(newKey);
          await ServerService.saveGuildEncryptionKeys(guildId, keys);
          await ChatService.joinGuildRoom(guildId,
              encryptionKey: newKey, encryptionKeys: keys);
        }
        debugPrint(
            'demoteMember: encryption key rotated and cached in secure storage');
      }
      await _refreshGuildData(guildId);
    }
  }

  Future<void> transferOwnership(String guildId, String targetUid) async {
    final res = await ServerService.transferOwnership(guildId, targetUid);
    if (res != null &&
        await _notifyServerResult(res, _t.notif('guildTransferFail'))) {
      // Handle encryption key rotation from server
      final newKey = res['encryption_key'] as String?;
      if (newKey != null) {
        if (_activeGuildId == guildId) {
          final keysRes = await ServerService.getGuildChatKey(guildId);
          final keys = keysRes?['keys'] is List
              ? (keysRes!['keys'] as List).whereType<String>().toList()
              : <String>[];
          if (!keys.contains(newKey)) keys.add(newKey);
          await ServerService.saveGuildEncryptionKeys(guildId, keys);
          await ChatService.joinGuildRoom(guildId,
              encryptionKey: newKey, encryptionKeys: keys);
        }
        debugPrint(
            'transferOwnership: encryption key rotated and cached in secure storage');
      }
      await _refreshGuildData(guildId);
    }
  }

  Future<void> updateGuildSettings(
    String guildId, {
    String? name,
    String? description,
    String? logoUrl,
    GuildJoinType? joinType,
    int? minLevel,
    int? maxMembers,
  }) async {
    final res = await ServerService.updateGuild(
      guildId,
      name: name,
      description: description,
      logoUrl: logoUrl,
      joinType: joinType,
      minLevel: minLevel,
      maxMembers: maxMembers,
    );
    if (await _notifyServerResult(res, _t.notif('guildUpdateFail'))) {
      await _refreshMyGuilds();
    }
  }

  // ====== INVITATIONS ======

  Future<void> inviteToGuild(String guildId, String username) async {
    final res = await ServerService.inviteToGuild(guildId, username);
    await _notifyServerResult(res, _t.notif('guildInviteFail'));
  }

  Future<void> respondToInvitation(String invitationId, bool accept) async {
    final res = await ServerService.respondToInvitation(invitationId, accept);
    if (await _notifyServerResult(res, _t.notif('guildRespondFail'))) {
      await _refreshMyGuilds();
    }
  }

  Future<void> loadGuildInvitations() async {
    final invitations = await ServerService.getMyInvitations();
    if (invitations != null) {
      final invs = invitations.map((i) => GuildInvitation.fromJson(i)).toList();
      state = state.copyWith(guildInvitations: invs);
    }
  }

  // ====== QUÊTES DE GUILDE ======

  Future<void> loadGuildQuests(String guildId) async {
    final quests = await ServerService.getGuildQuests(guildId);
    if (quests != null) {
      final q = quests.map((q) => GuildQuest.fromJson(q)).toList();
      state = state.copyWith(guildQuests: q);
    }
  }

  Future<void> createGuildQuest(
    String guildId, {
    required String title,
    required String description,
    required int xpReward,
    required int coinReward,
  }) async {
    final res = await ServerService.createGuildQuest(
        guildId, title, description, xpReward, coinReward);
    if (await _notifyServerResult(res, _t.notif('guildQuestCreateFail'))) {
      await loadGuildQuests(guildId);
      NotificationService.showFeedback(
          _t.success, _t.notif('guildQuestCreated'));
    }
  }

  Future<void> completeGuildQuest(String guildId, String questId) async {
    final res = await ServerService.completeGuildQuest(guildId, questId);
    if (await _notifyServerResult(res, _t.notif('guildQuestCompleteFail'))) {
      await loadGuildQuests(guildId);
      NotificationService.showFeedback(
          _t.success, _t.notif('guildQuestCompleted'));
    }
  }

  Future<void> deleteGuildQuest(String guildId, String questId) async {
    final res = await ServerService.deleteGuildQuest(guildId, questId);
    if (await _notifyServerResult(res, _t.notif('guildQuestCancelFail'))) {
      await loadGuildQuests(guildId);
      NotificationService.showFeedback(
          _t.success, _t.notif('guildQuestCancelled'));
    }
  }

  // ====== LOGS ======

  Future<void> loadGuildLogs(String guildId) async {
    final logs = await ServerService.getGuildLogs(guildId);
    if (logs != null) {
      final l = logs.map((l) => GuildLog.fromJson(l)).toList();
      state = state.copyWith(guildLogs: l);
    }
  }

  // ====== LEADERBOARD GUILDES ======

  Future<void> loadGuildLeaderboard() async {
    final leaderboard = await ServerService.getGuildLeaderboard();
    if (leaderboard != null) {
      final g = leaderboard.map((g) => Guild.fromJson(g)).toList();
      state = state.copyWith(guildLeaderboard: g);
    }
  }

  // ====== LEADERBOARD MONDIAL ======

  Future<void> loadLeaderboard() async {
    // Synchronise d'abord les progrès locaux pour que le classement reflète
    // la vraie progression du joueur. On n'envoie que les statistiques
    // publiques (fusion sans chiffrement) au lieu de toute la sauvegarde
    // chiffrée : pas de dérivation PBKDF2 ni de gros envoi à chaque
    // ouverture du classement.
    try {
      if (!await ServerService.isRegistered()) {
        await ServerService.register(ensureReferralCode());
      }
      await _syncLeaderboardStats();
    } catch (_) {}
    final data = await ServerService.getLeaderboard();
    if (data != null) {
      final entries = data.map(LeaderboardEntry.fromJson).toList();
      state = state.copyWith(leaderboard: entries);
    }
  }

  /// Envoie les statistiques publiques au classement (mode fusion) et récupère
  /// les valeurs maximales du serveur, sans toucher à la sauvegarde chiffrée.
  Future<void> _syncLeaderboardStats() async {
    final res = await ServerService.syncData(
      _publicStatsMap(),
      mode: 'merge',
      timeout: const Duration(seconds: 8),
    );
    if (res == null) return;
    final data = res['data'];
    if (data is! Map) return;
    if (_mergeMaxUserStats(Map<String, dynamic>.from(data))) {
      _saveAllToHive();
    }
  }

  /// Recherche un joueur par pseudo et renvoie son rang mondial.
  Future<List<LeaderboardEntry>?> searchLeaderboard(String query) async {
    final data = await ServerService.searchLeaderboard(query);
    if (data == null) return null;
    return data.map(LeaderboardEntry.fromJson).toList();
  }

  // ====== PROFIL PUBLIC ======

  Future<void> loadUserProfile(String uid) async {
    final profile = await ServerService.getUserProfile(uid);
    if (profile != null) {
      // Could store in state or return directly
    }
  }

  // ====== CHAT GUILDE ======

  Future<String?> getGuildChatKey(String guildId) async {
    final res = await ServerService.getGuildChatKey(guildId);
    if (res != null && res['key'] != null) {
      return res['key'] as String;
    }
    return null;
  }

  Future<void> addChatMessage(String senderId, String text) async {
    final msg = ChatMessage(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      senderId: senderId,
      senderName: senderId,
      text: text,
      timestamp: DateTime.now(),
    );
    state = state.copyWith(
      guildMessages: [...state.guildMessages, msg],
    );
  }

  Future<void> sendGuildMessage(String text) async {
    if (state.currentGuild == null) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final guildId = state.currentGuild!.id;
    final room = 'guild_$guildId';

    // Optimistic insertion: add message immediately with temp ID
    final tempId = 'temp_${DateTime.now().millisecondsSinceEpoch}';
    final user = state.user;
    final tempMsg = ChatMessage(
      id: tempId,
      senderName: user.pseudo,
      senderId: user.uid,
      text: trimmed,
      timestamp: DateTime.now(),
      room: room,
    );

    state = state.copyWith(guildMessages: [...state.guildMessages, tempMsg]);

    // Send with retry logic (max 2 attempts: initial + 1 retry with key refresh)
    const maxAttempts = 2;
    bool success = false;
    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      success = ChatService.sendMessage(trimmed);
      if (success) break;

      if (attempt < maxAttempts) {
        debugPrint(
            'sendGuildMessage: attempt $attempt failed, refreshing key and retrying...');
        // Re-fetch encryption key and re-join room
        await _refreshGuildEncryptionKey(guildId);
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }

    if (!success) {
      // Remove temp message on failure and show error
      state = state.copyWith(
        guildMessages:
            state.guildMessages.where((m) => m.id != tempId).toList(),
      );
      debugPrint(
          'sendGuildMessage: failed after $maxAttempts attempts, temp message removed');
      NotificationService.showFeedback('Chat', _t.notif('chatSendFail'));
    }
  }

  // ====== WEEKLY XP LOG ======

  List<int> getWeeklyXpLog() => List.from(state.weeklyXpLog);

  int get totalWeeklyXp => state.weeklyXpLog.fold(0, (a, b) => a + b);

  void _addWeeklyXp(int amount) {
    if (amount <= 0) return;
    final now = DateTime.now();
    final today = dateOnly(now, dayEndHour: _dayEndHour);
    final thisMonday =
        DateTime(today.year, today.month, today.day - (today.weekday - 1));
    final lastWeekStart = state.lastWeeklyLogWeekStart;

    bool newWeek =
        lastWeekStart == null || !isSameDay(lastWeekStart, thisMonday);
    if (newWeek) {
      state = state.copyWith(
          weeklyXpLog: List.filled(7, 0), lastWeeklyLogWeekStart: thisMonday);
    }

    final idx = today.weekday - 1; // Monday=0 … Sunday=6
    var log = List<int>.from(state.weeklyXpLog);
    if (log.length != 7) log = List.filled(7, 0);
    log[idx] += amount;
    state = state.copyWith(weeklyXpLog: log);
  }
}

final gameProvider =
    NotifierProvider<GameNotifier, GameState>(GameNotifier.new);

enum ServerStatus {
  unknown,
  connected,
  warning,
  disconnected,
}

class ServerStatusNotifier extends Notifier<ServerStatus>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _paused = false;

  @override
  ServerStatus build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _timer?.cancel();
    });
    _startPeriodicCheck();
    // Initial check
    _checkServer();
    return ServerStatus.unknown;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _paused = state != AppLifecycleState.resumed;
    if (_paused) {
      _timer?.cancel();
    } else {
      _startPeriodicCheck();
      _checkServer();
    }
  }

  void _startPeriodicCheck() {
    _timer?.cancel();
    if (_paused) return;
    // 60 s suffisent pour un indicateur de statut et économisent la batterie.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _checkServer());
  }

  Future<void> _checkServer() async {
    try {
      final res = await ServerService.healthCheck();
      if (!ref.mounted) return;
      if (res != null) {
        final status = res['status'] as String?;
        if (status == 'ok' ||
            status == 'registered' ||
            status == 'existing' ||
            status == 'created') {
          state = ServerStatus.connected;
        } else {
          state = ServerStatus.warning;
        }
      } else {
        state = ServerStatus.disconnected;
      }
    } catch (e) {
      if (ref.mounted) state = ServerStatus.disconnected;
    }
  }
}

final serverStatusProvider =
    NotifierProvider<ServerStatusNotifier, ServerStatus>(
        ServerStatusNotifier.new);
