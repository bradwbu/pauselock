import 'dart:convert';
import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pauselock_app/main.dart';
import 'package:pauselock_app/src/services/auth_service.dart';
import 'package:pauselock_app/src/services/local_storage_service.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalStorageService.initialize();
    AuthService.resetForTesting();
    AuthService.configureForTesting(
      uriBuilder: (path) => Uri.parse('http://localhost$path'),
      client: MockClient((request) async => http.Response('[]', 200)),
    );
    PauselockClient.resetForTesting();
    PauselockClient.initialize(
      'http://localhost',
      client: MockClient((request) async {
        if (request.url.path == '/hero/all') {
          return http.Response(
            jsonEncode({
              'heroes': [
                {
                  'id': 1,
                  'name': 'Test Hero',
                  'wins': 60,
                  'losses': 40,
                  'winRate': 60.0,
                  'pickRate': 100.0,
                  'tier': 'S+',
                  'dataSource': 'live',
                }
              ],
              'refreshedAt': '2026-12-30T12:00:00.000Z',
            }),
            200,
          );
        }
        if (request.url.path == '/stats/global') {
          return http.Response(
            jsonEncode({
              'activePlayers': 100,
              'analyzedMatches': 200,
              'averageWinRate': 50.0,
              'dataSource': 'live',
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );
  });

  tearDown(AuthService.resetForTesting);

  testWidgets('App renders navigation with mocked live services',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PauselockApp());
    await tester.pumpAndSettle();
    expect(find.text('PAUSELOCK'), findsWidgets);
    final exception = tester.takeException();
    expect(exception, isNull, reason: '$exception');
    expect(find.text('Tier List'), findsWidgets);
    expect(find.text('Hero Builds'), findsWidgets);
    expect(find.text('Featured Builds'), findsNothing);
    expect(find.text('Leaderboard'), findsWidgets);
  });
}
