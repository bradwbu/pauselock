import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pauselock_app/src/pages/builds/builds_page.dart';
import 'package:pauselock_app/src/pages/builds/curated_build_detail_page.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';

Map<String, dynamic> guide() => {
      'heroId': 1,
      'buildName': 'Core progression',
      'description': 'Curated candidate guide.',
      'playstyle': 'Close-range pressure',
      'referenceBuildId': 714638,
      'source': {'name': 'Research', 'url': 'https://example.com/guide'},
      'published': true,
      'phases': {
        for (final phase in ['early', 'mid', 'late'])
          phase: {
            'core': [
              {
                'itemId': 1,
                'name': 'Opening Item',
                'cost': 800,
                'slotType': 'weapon',
                'note': 'Early sustain.',
                'imbueAbility': '',
              },
            ],
            'optional': [
              {
                'itemId': 2,
                'name': 'Counter Item',
                'cost': 1600,
                'slotType': 'vitality',
                'note': 'Vs spirit lanes.',
                'imbueAbility': 'Ability One',
              },
            ],
          },
      },
      'skillOrder': [
        for (var i = 1; i <= 16; i++)
          {
            'ability': 'ability${(i % 4) + 1}',
            'tier': i % 4 == 0 ? 1 : 0,
            'unlock': i % 4 != 0,
          },
      ],
      'abilities': {
        for (var i = 1; i <= 4; i++)
          'ability$i': {
            'name': 'Ability $i',
            'description': 'Ability description.',
            'cooldown': '10s',
            'stats': [
              {'label': 'Damage', 'value': '20'},
            ],
            'tiers': [
              for (var tier = 1; tier <= 3; tier++)
                {'tier': tier, 'description': 'Upgrade $tier'},
            ],
          },
      },
    };

void main() {
  final requestedPaths = <String>[];

  setUp(() {
    requestedPaths.clear();
    PauselockClient.resetForTesting();
    PauselockClient.initialize(
      'http://localhost',
      client: MockClient((request) async {
        requestedPaths.add(request.url.path);
        if (request.url.path == '/hero/all') {
          return http.Response(
            jsonEncode({
              'heroes': [
                {
                  'id': 1,
                  'name': 'Abrams',
                  'heroType': 'Brawler',
                  'complexity': 2,
                  'winRate': 51.7,
                  'pickRate': 3.4,
                  'tier': 'A',
                  'dataSource': 'live',
                },
              ],
              'refreshedAt': '2026-12-31T12:00:00Z',
            }),
            200,
          );
        }
        if (request.url.path == '/hero/1') {
          return http.Response(
            jsonEncode({
              'id': 1,
              'name': 'Abrams',
              'heroType': 'Brawler',
              'winRate': 51.7,
              'pickRate': 3.4,
              'tier': 'A',
            }),
            200,
          );
        }
        if (request.url.path == '/curated-builds') {
          return http.Response(
              jsonEncode({
                'schemaVersion': 1,
                'builds': [guide()]
              }),
              200);
        }
        if (request.url.path == '/curated-builds/1') {
          return http.Response(jsonEncode(guide()), 200);
        }
        if (request.url.path == '/item/all') {
          return http.Response('[]', 200);
        }
        return http.Response('[]', 200);
      }),
    );
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: '/builds',
        routes: [
          GoRoute(path: '/builds', builder: (_, __) => page),
          GoRoute(
            path: '/builds/:heroId',
            builder: (_, state) => CuratedBuildDetailPage(
              heroId: int.parse(state.pathParameters['heroId']!),
            ),
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('hero grid previews curated guides and opens by hero ID',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const BuildsPage());

    expect(find.text('DEADLOCK HEROES & BUILDS'), findsOneWidget);
    expect(find.text('Abrams'), findsWidgets);
    expect(find.text('Open the build guide'), findsOneWidget);
    expect(requestedPaths, isNot(contains('/build/all')));
    expect(requestedPaths, isNot(contains('/build/featured')));

    await tester.tap(find.byKey(const ValueKey('hero-build-1')));
    await tester.pumpAndSettle();
    expect(find.text('ABRAMS'), findsOneWidget);
    expect(find.text('Early game'), findsOneWidget);
    expect(find.text('Opening Item'), findsWidgets);
    expect(find.text('In-game build ID: 714638'), findsOneWidget);
  });

  testWidgets('guide keeps phase options and all 16 skill levels on mobile',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const CuratedBuildDetailPage(heroId: 1));

    expect(find.text('CURATED CANDIDATE · READY FOR PLAYTEST FEEDBACK'),
        findsOneWidget);
    expect(find.text('Counter Item'), findsWidgets);
    expect(find.text('Vs spirit lanes.'), findsWidgets);
    await tester.dragUntilVisible(
      find.text('LEVEL 1'),
      find.byType(CustomScrollView),
      const Offset(0, -400),
    );
    expect(find.text('LEVEL 1'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('LEVEL 16'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('LEVEL 16'), findsOneWidget);
    expect(find.text('Ability 4'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
