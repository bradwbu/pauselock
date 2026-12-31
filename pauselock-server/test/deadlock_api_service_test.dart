import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:pauselock_server/src/services/deadlock_api_service.dart';
import 'package:pauselock_server/src/services/hero_tier_calculator.dart';
import 'package:test/test.dart';

http.Response jsonResponse(String body) =>
    http.Response(body, 200, headers: {'Content-Type': 'application/json'});

void main() {
  Map<String, dynamic> heroAsset(int id, String name) => {
        'id': id,
        'name': name,
        'player_selectable': true,
        'hero_type': 'marksman',
        'description': {},
        'images': {},
        'starting_stats': {},
        'tags': [],
        'items': {},
      };

  test('hero statistics and tiers use only live wins and losses', () async {
    final api = DeadlockApiService(
      client: MockClient((request) async {
        if (request.url.path == '/v1/assets/heroes') {
          return jsonResponse(jsonEncode([
            heroAsset(1, 'Strong'),
            heroAsset(2, 'Weak'),
          ]));
        }
        if (request.url.path == '/v1/analytics/hero-ban-stats') {
          return jsonResponse(jsonEncode([
            {'hero_id': 1, 'bans': 10},
          ]));
        }
        return jsonResponse(jsonEncode([
          {
            'hero_id': 1,
            'wins': 700,
            'losses': 300,
            'matches': 1000,
            'players': 80,
          },
          {
            'hero_id': 2,
            'wins': 200,
            'losses': 800,
            'matches': 1000,
            'players': 20,
          },
        ]));
      }),
    );
    final heroes = await api.getHeroes();
    expect(heroes[0]['winRate'], 70.0);
    expect(heroes[0]['pickRate'], 50.0);
    expect(heroes[0]['banRate'], 100.0);
    expect(heroes[0]['tier'], 'S+');
    expect(heroes[0]['dataSource'], 'live');
    expect(heroes[1]['winRate'], 20.0);
    expect(heroes[1]['tier'], 'C');
  });

  test('upstream failure propagates without demo substitution', () async {
    final api = DeadlockApiService(
      client: MockClient((request) async => http.Response('offline', 503)),
    );
    await expectLater(api.getHeroes(), throwsA(isA<HttpException>()));
    await expectLater(api.getBuilds(), throwsA(isA<HttpException>()));
    await expectLater(api.getItems(), throwsA(isA<HttpException>()));
  });

  test('HTML upstream responses are rejected as non-JSON', () async {
    final api = DeadlockApiService(
      client: MockClient((request) async => http.Response(
            '<!doctype html><title>Upstream unavailable</title>',
            200,
            headers: {'Content-Type': 'text/html'},
          )),
    );
    await expectLater(api.getHeroes(), throwsA(isA<HttpException>()));
  });

  test('live builds contain actual upstream values and no fake match metrics',
      () async {
    final api = DeadlockApiService(
      client: MockClient((request) async {
        if (request.url.path == '/v1/builds') {
          return jsonResponse(jsonEncode([
            {
              'hero_build': {
                'hero_build_id': 42,
                'hero_id': 1,
                'name': 'Live Build',
                'details': {'mod_categories': []},
              },
              'num_favorites': 12,
              'num_weekly_favorites': 4,
            }
          ]));
        }
        if (request.url.path == '/v1/assets/items') {
          return jsonResponse('[]');
        }
        return jsonResponse('[]');
      }),
    );
    final builds = await api.getBuilds();
    expect(builds.single['upvotes'], 12);
    expect(builds.single['weeklyFavorites'], 4);
    expect(builds.single['winRate'], isNull);
    expect(builds.single['matchesPlayed'], isNull);
  });

  test('retired item references preserve the live build and its ID', () async {
    final api = DeadlockApiService(
      client: MockClient((request) async {
        if (request.url.path == '/v1/builds') {
          return jsonResponse(jsonEncode([
            {
              'hero_build': {
                'hero_build_id': 42,
                'hero_id': 1,
                'name': 'Live Build',
                'details': {
                  'mod_categories': [
                    {
                      'mods': [
                        {'ability_id': 869090587},
                      ],
                    },
                  ],
                },
              },
            },
          ]));
        }
        return jsonResponse('[]');
      }),
    );
    final builds = await api.getBuilds(featuredOnly: true);
    expect(builds.single['itemIds'], ['869090587']);
    expect(builds.single['items'], isEmpty);
    expect(builds.single['itemDetails'].single['id'], 869090587);
    expect(builds.single['itemDetails'].single['name'],
        'Unavailable item 869090587');
  });

  test('items request keeps the full asset path and parses live items',
      () async {
    final api = DeadlockApiService(
      client: MockClient((request) async {
        expect(request.url.path, '/v1/assets/items');
        return jsonResponse(jsonEncode([
          {
            'id': 1,
            'type': 'upgrade',
            'class_name': 'upgrade_test',
            'name': 'Real Item',
            'cost': 800,
            'item_tier': 1,
          }
        ]));
      }),
    );
    final items = await api.getItems();
    expect(items.single.name, 'Real Item');
  });

  test('force refresh bypasses cache and records actual fetch time', () async {
    var calls = 0;
    var now = DateTime.utc(2026, 12, 30, 12);
    final api = DeadlockApiService(
      now: () => now,
      client: MockClient((request) async {
        calls++;
        if (request.url.path == '/v1/assets/heroes') {
          return jsonResponse(jsonEncode([heroAsset(1, 'Hero')]));
        }
        return jsonResponse('[]');
      }),
    );
    await api.getHeroes();
    final first = api.lastRefreshedAt(
      api.apiBaseUrl,
      '/v1/analytics/hero-stats',
    );
    expect(first, now);
    await api.getHeroes();
    expect(calls, 3);

    now = now.add(const Duration(minutes: 5));
    await api.getHeroes(forceRefresh: true);
    expect(calls, 6);
    expect(
      api.lastRefreshedAt(api.apiBaseUrl, '/v1/analytics/hero-stats'),
      now,
    );
  });

  group('HeroTierCalculator', () {
    test('observed win rate is independent from smoothing', () {
      expect(HeroTierCalculator.observedWinRate(90, 10), 90);
      expect(HeroTierCalculator.scoreFor(90, 10), closeTo(53.636, 0.001));
      expect(HeroTierCalculator.classify(90, 10), 'S');
      expect(HeroTierCalculator.observedWinRate(0, 0), isNull);
      expect(HeroTierCalculator.classify(0, 0), isNull);
    });

    test('strong and weak large samples map to outer tiers', () {
      expect(HeroTierCalculator.classify(10000, 0), 'S+');
      expect(HeroTierCalculator.classify(0, 10000), 'C');
      expect(HeroTierCalculator.classify(600, 400), 'S+');
      expect(HeroTierCalculator.classify(500, 500), 'A');
      expect(HeroTierCalculator.classify(480, 520), 'B');
    });
  });
}
