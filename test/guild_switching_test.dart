import 'package:flutter_test/flutter_test.dart';
import 'package:life_rpg_dev/models/game_models.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';

// L'app autorise plusieurs guildes (jusqu'à 5, comme le site web). Depuis la
// liste « Mes guildes » on choisit celle à voir, et le retour en arrière
// (GameNotifier.closeGuild) doit revenir à la liste pour pouvoir changer de
// guilde sans perdre les autres guildes de l'utilisateur.
void main() {
  group('changement de guilde', () {
    GameState stateWithTwoGuilds() => GameState.fromJson({
      'user': {'uid': '1', 'pseudo': 'Testeur'},
      'currentGuild': {'id': 'g1', 'name': 'Guilde 1'},
      'myGuilds': [
        {'id': 'g1', 'name': 'Guilde 1'},
        {'id': 'g2', 'name': 'Guilde 2'},
      ],
      'guildMembers': [
        {
          'id': 'm1',
          'pseudo': 'Membre',
          'level': 3,
          'xp': 10,
          'role': 'member',
        },
      ],
      'guildMessages': [
        {
          'id': 'msg1',
          'senderName': 'Membre',
          'senderId': 'm1',
          'text': 'salut',
          'timestamp': '2026-01-01T10:00:00Z',
        },
      ],
    });

    test('fermer la guilde active vide la vue de détail mais garde la liste', () {
      final state = stateWithTwoGuilds();
      expect(state.currentGuild, isNotNull);
      expect(state.guildMembers, hasLength(1));

      // Même transition que GameNotifier.closeGuild().
      final cleared = state.copyWith(
        clearCurrentGuild: true,
        guildMembers: [],
        guildQuests: [],
        guildLogs: [],
        guildMessages: [],
      );

      expect(cleared.currentGuild, isNull);
      expect(cleared.guildMembers, isEmpty);
      expect(cleared.guildMessages, isEmpty);
      expect(
        cleared.myGuilds.map((g) => g.id).toList(),
        ['g1', 'g2'],
        reason: 'les autres guildes doivent rester sélectionnables',
      );
    });

    test('on peut sélectionner une autre guilde depuis la liste', () {
      final state = stateWithTwoGuilds();
      final other = state.myGuilds.firstWhere((g) => g.id == 'g2');

      // Même transition que GameNotifier.selectGuild().
      final switched = state.copyWith(currentGuild: other, guildMessages: []);

      expect(switched.currentGuild?.id, 'g2');
      expect(switched.guildMessages, isEmpty);
      expect(switched.myGuilds, hasLength(2));
    });

    test('les listes du serveur ne sont ni sauvegardées ni synchronisées', () {
      final state = GameState.fromJson({
        'user': {'uid': '1', 'pseudo': 'Testeur'},
        'currentGuild': {'id': 'g1', 'name': 'Guilde 1'},
        'myGuilds': [
          {'id': 'g1', 'name': 'Guilde 1'},
        ],
        'availableGuilds': [
          {'id': 'g2', 'name': 'Guilde 2'},
        ],
        'guildLeaderboard': [
          {'id': 'g2', 'name': 'Guilde 2'},
        ],
        'guildMembers': [
          {'id': 'm1', 'pseudo': 'Membre'},
        ],
        'guildQuests': [
          {'id': 'q1', 'title': 'Donjon'},
        ],
        'guildLogs': [
          {'id': 'l1'},
        ],
        'guildMessages': [
          {'id': 'msg1', 'text': 'salut'},
        ],
        'leaderboard': [
          {'pseudo': 'Joueur', 'level': 2, 'totalXp': 50, 'streak': 1},
        ],
      });

      final json = state.toJson();
      // Ces données viennent du serveur et peuvent être volumineuses : elles
      // ne doivent pas gonfler la sauvegarde Hive ni l'envoi de sync.
      for (final key in [
        'availableGuilds',
        'guildLeaderboard',
        'guildMembers',
        'guildInvitations',
        'guildQuests',
        'guildLogs',
        'guildMessages',
        'leaderboard',
        'guildEncryptionKeys',
      ]) {
        expect(json.containsKey(key), isFalse, reason: key);
      }
      // Les données locales utiles hors ligne restent sauvegardées.
      expect(json['myGuilds'], hasLength(1));
      expect(json['currentGuild'], isNotNull);
    });
  });

  group('raisons de non-adhésion affichées dans Trouver une guilde', () {
    Guild guild({
      String id = 'g1',
      GuildJoinType type = GuildJoinType.open,
      int minLevel = 0,
      int maxMembers = 5,
      int memberCount = 0,
    }) =>
        Guild(
          id: id,
          name: 'Guilde $id',
          description: '',
          joinType: type,
          minLevel: minLevel,
          maxMembers: maxMembers,
          memberCount: memberCount,
        );

    List<Guild> myGuilds(int count) =>
        [for (var i = 0; i < count; i++) guild(id: 'mine$i')];

    test('guilde ouverte rejoignable', () {
      expect(
        guildJoinBlockReason(guild: guild(), myGuilds: [], userLevel: 1),
        isNull,
      );
    });

    test('déjà membre', () {
      expect(
        guildJoinBlockReason(
            guild: guild(id: 'mine0'), myGuilds: myGuilds(1), userLevel: 5),
        GuildJoinBlockReason.alreadyMember,
      );
    });

    test('guilde complète', () {
      expect(
        guildJoinBlockReason(
            guild: guild(memberCount: 5, maxMembers: 5),
            myGuilds: [],
            userLevel: 5),
        GuildJoinBlockReason.full,
      );
    });

    test('limite de 5 guildes atteinte', () {
      expect(
        guildJoinBlockReason(
            guild: guild(), myGuilds: myGuilds(5), userLevel: 5),
        GuildJoinBlockReason.maxGuilds,
      );
    });

    test('critère de niveau non rempli', () {
      expect(
        guildJoinBlockReason(
            guild: guild(type: GuildJoinType.criteria, minLevel: 10),
            myGuilds: [],
            userLevel: 4),
        GuildJoinBlockReason.levelTooLow,
      );
      expect(
        guildJoinBlockReason(
            guild: guild(type: GuildJoinType.criteria, minLevel: 4),
            myGuilds: [],
            userLevel: 4),
        isNull,
      );
    });

    test('guilde privée : candidature toujours possible', () {
      expect(
        guildJoinBlockReason(
            guild: guild(
                type: GuildJoinType.private,
                minLevel: 10,
                memberCount: 5,
                maxMembers: 5),
            myGuilds: myGuilds(5),
            userLevel: 1),
        isNull,
      );
    });
  });
}
