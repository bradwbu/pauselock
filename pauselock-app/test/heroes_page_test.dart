import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pauselock_app/src/pages/heroes/heroes_page.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';

void main() {
  late int refreshCalls;

  List<Map<String, dynamic>> heroes() => [
        {
          'id': 1,
          'name': 'Graves',
          'heroType': 'Mystic',
          'wins': 560,
          'losses': 440,
          'winRate': 56.0,
          'pickRate': 4.5,
          'banRate': 10.0,
          'matchesPlayed': 1000,
          'tier': 'S+',
          'tierScore': 56.0,
          'dataSource': 'live',
        },
        {
          'id': 2,
          'name': 'Abrams',
          'heroType': 'Brawler',
          'wins': 520,
          'losses': 480,
          'winRate': 52.0,
          'pickRate': 5.0,
          'banRate': 4.0,
          'matchesPlayed': 1000,
          'tier': 'A',
          'tierScore': 51.0,
          'dataSource': 'live',
        },
      ];

  setUp(() {
    refreshCalls = 0;
    PauselockClient.resetForTesting();
    PauselockClient.initialize(
      'http://localhost',
      client: MockClient((request) async {
        expect(request.url.path, anyOf('/hero/all', '/hero/refresh'));
        if (request.method == 'POST') refreshCalls++;
        return http.Response(
          jsonEncode({
            'heroes': heroes(),
            'refreshedAt': '2026-12-31T12:00:00.000Z',
          }),
          200,
        );
      }),
    );
  });

  Future<void> pumpPage(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/heroes',
      routes: [
        GoRoute(path: '/heroes', builder: (_, __) => const HeroesPage()),
        GoRoute(
          path: '/heroes/:heroId',
          builder: (_, state) =>
              Text('Detail ${state.pathParameters['heroId']}'),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop tier table expands real live hero details',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPage(tester);

    expect(find.text('HERO\nTIER LIST'), findsOneWidget);
    expect(
        find.text(
            '2 heroes · Click a row for wins, losses, tier score, and ban rate. '
            'Tiers use a 1,000-match, 50% prior to reduce small-sample extremes.'),
        findsOneWidget);
    expect(find.text('S+ TIER'), findsOneWidget);
    expect(find.text('Marksmen'), findsOneWidget);

    final row = find.byKey(const ValueKey('hero-analytics-row-1'));
    final inkWell = tester.widget<InkWell>(row);
    inkWell.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('WINS'), findsOneWidget);
    expect(find.text('560'), findsOneWidget);
    expect(find.text('LOSSES'), findsOneWidget);
    expect(find.text('440'), findsOneWidget);
    expect(find.text('TIER SCORE'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh requests new live data', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPage(tester);

    final refresh = find.widgetWithText(TextButton, 'Refresh live data');
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(refreshCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search filters heroes and narrow view uses cards',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPage(tester);

    final search = find.byType(TextField);
    await tester.ensureVisible(search);
    await tester.enterText(search, 'Abrams');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hero-mobile-card-1')), findsNothing);
    expect(find.text('Abrams'), findsWidgets);
    expect(find.byKey(const ValueKey('hero-mobile-card-2')), findsOneWidget);
    expect(find.text('WIN RATE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
