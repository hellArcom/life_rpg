import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:life_rpg_dev/providers/game_provider.dart';
import 'package:life_rpg_dev/services/server_service.dart';
import 'package:life_rpg_dev/ui/screens/referral_screen.dart';

/// Parrainage côté client : un appareil jamais enregistré doit pouvoir saisir
/// un code, et une réponse perdue (« already » avec le bon parrain) doit
/// quand même créditer la récompense du filleul, une seule fois.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;
  late Future<http.Response> Function(http.Request) handler;

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  setUp(() {
    requests = [];
    ServerService.resetRegistrationCache();
    ServerService.httpClient = MockClient((req) async {
      requests.add(req);
      return handler(req);
    });
  });

  Map<String, dynamic> bodyOf(http.Request req) =>
      jsonDecode(req.body) as Map<String, dynamic>;

  test('appareil non enregistré : register puis submit, récompense accordée',
      () async {
    handler = (req) async {
      if (req.url.path == '/api/v1/register') {
        return http.Response(
            jsonEncode({
              'status': 'created',
              'referral_code': 'ZZZZ2222',
            }),
            201);
      }
      if (req.url.path == '/api/v1/referral/submit') {
        return http.Response(
            jsonEncode({
              'status': 'ok',
              'referral_code': 'ZZZZ2222',
            }),
            200);
      }
      return http.Response('{}', 404);
    };

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(gameProvider.notifier).ensureReferralCode();
    final before = container.read(gameProvider).user;

    final status =
        await container.read(gameProvider.notifier).submitReferral('abc234xy');

    expect(status, 'ok');
    final after = container.read(gameProvider).user;
    expect(after.referralSubmitted, isTrue);
    expect(after.referredBy, 'ABC234XY');
    expect(after.referralCode, 'ZZZZ2222');
    expect(after.coins, before.coins + GameNotifier.refereeRewardCoins);
    expect(after.globalXp, before.globalXp + GameNotifier.refereeRewardXp);
    expect(requests.map((r) => r.url.path).toList(), [
      '/api/v1/register',
      '/api/v1/referral/submit',
    ]);
    expect(bodyOf(requests.last)['code'], 'ABC234XY');
  });

  test('réponse perdue : already + referred_by correspond au code saisi',
      () async {
    handler = (req) async {
      if (req.url.path == '/api/v1/register') {
        return http.Response(
            jsonEncode({
              'status': 'created',
              'referral_code': 'ZZZZ2222',
            }),
            201);
      }
      return http.Response(
          jsonEncode({
            'status': 'already',
            'referred_by': 'ABC234XY',
            'referral_code': 'ZZZZ2222',
          }),
          200);
    };

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(gameProvider.notifier).ensureReferralCode();
    final before = container.read(gameProvider).user;

    final status =
        await container.read(gameProvider.notifier).submitReferral('ABC234XY');

    expect(status, 'ok');
    final after = container.read(gameProvider).user;
    expect(after.referralSubmitted, isTrue);
    expect(after.referredBy, 'ABC234XY');
    expect(after.coins, before.coins + GameNotifier.refereeRewardCoins);
    expect(after.globalXp, before.globalXp + GameNotifier.refereeRewardXp);

    // Une seconde tentative ne redonne rien.
    final second = await container
        .read(gameProvider.notifier)
        .submitReferral('ABC234XY');
    expect(second, 'already');
    expect(container.read(gameProvider).user.coins, after.coins);
  });

  test('already avec un autre parrain : pas de récompense', () async {
    handler = (req) async {
      if (req.url.path == '/api/v1/register') {
        return http.Response(
            jsonEncode({
              'status': 'created',
              'referral_code': 'ZZZZ2222',
            }),
            201);
      }
      return http.Response(
          jsonEncode({
            'status': 'already',
            'referred_by': 'OTHER234',
            'referral_code': 'ZZZZ2222',
          }),
          200);
    };

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(gameProvider.notifier).ensureReferralCode();
    final before = container.read(gameProvider).user;

    final status =
        await container.read(gameProvider.notifier).submitReferral('ABC234XY');

    expect(status, 'already');
    final after = container.read(gameProvider).user;
    expect(after.referralSubmitted, isFalse);
    expect(after.coins, before.coins);
    expect(after.globalXp, before.globalXp);
  });

  test('le partage de parrainage contient le code et le lien F-Droid', () {
    final text = buildReferralShareText(
        'Rejoins-moi sur Life RPG avec mon code ', 'ABC234XY');
    expect(text, contains('ABC234XY'));
    expect(text, contains('https://f-droid.org/packages/com.arcom.life_rpg/'));
    expect(text, isNot(contains('liferpg.dpdns.org')));
  });

  test('code mal formé : refusé sans appel réseau', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      await container.read(gameProvider.notifier).submitReferral('abc'),
      'invalid',
    );
    expect(requests, isEmpty);
  });
}
