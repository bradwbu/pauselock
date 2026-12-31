import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';

void main() {
  late List<http.Request> requests;

  http.Client respond(Object Function(http.Request request) handler) {
    return MockClient((request) async {
      requests.add(request);
      final response = handler(request);
      return http.Response(jsonEncode(response), 200,
          headers: {'Content-Type': 'application/json'});
    });
  }

  setUp(() {
    requests = [];
    PauselockClient.resetForTesting();
  });

  test('client normalizes base path and encodes query parameters', () async {
    PauselockClient.initialize(
      'http://localhost:8080/api',
      client: respond((request) => []),
    );
    await PauselockClient.searchPlayers('A name & more');

    expect(
        requests.single.url,
        Uri.parse(
            'http://localhost:8080/api/player/search?query=A+name+%26+more'));
    expect(requests.single.headers['Accept'], 'application/json');
  });

  test('hero list converts filters to strings', () async {
    PauselockClient.initialize(
      'http://localhost:8080',
      client: respond((request) => {'heroes': [], 'refreshedAt': null}),
    );
    await PauselockClient.getAllHeroes(filter: {'limit': 6, 'active': true});

    expect(
        requests.single.url.queryParameters, {'limit': '6', 'active': 'true'});
  });

  test('items are keyed by numeric ID and served from cache', () async {
    PauselockClient.initialize(
      'http://localhost:8080',
      client: respond((request) => [
            {'id': '42', 'name': 'Test Item', 'cost': 800}
          ]),
    );
    expect((await PauselockClient.getAllItems())[42]?['name'], 'Test Item');
    expect((await PauselockClient.getItemById(42))?['cost'], 800);
    await PauselockClient.getAllItems();
    expect(requests, hasLength(1));
  });

  test('failed item request uses direct asset fallback', () async {
    PauselockClient.initialize(
      'http://localhost:8080',
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'localhost') {
          return http.Response('unavailable', 503);
        }
        return http.Response(
          jsonEncode([
            {'id': 7, 'name': 'Fallback Item'}
          ]),
          200,
        );
      }),
    );
    expect((await PauselockClient.getAllItems())[7]?['name'], 'Fallback Item');
    expect(requests.last.url.host, 'api.deadlock-api.com');
  });

  test('build detail resolves items and hero image', () async {
    PauselockClient.initialize(
      'http://localhost:8080',
      client: respond((request) {
        return switch (request.url.path) {
          '/build/9' => {
              'id': 9,
              'heroId': 3,
              'itemIds': ['42'],
            },
          '/item/all' => [
              {'id': 42, 'name': 'Resolved Item', 'cost': 1600}
            ],
          '/hero/all' => {
              'heroes': [
                {'id': 3, 'iconUrl': 'hero.png'}
              ],
              'refreshedAt': null,
            },
          _ => throw StateError('Unexpected path: ${request.url.path}'),
        };
      }),
    );
    final build = await PauselockClient.getBuildById(9);
    expect(build?['itemIds'].single['name'], 'Resolved Item');
    expect(build?['heroIconUrl'], 'hero.png');
  });

  test('non-success responses and malformed JSON throw live-data errors',
      () async {
    PauselockClient.initialize(
      'http://localhost:8080',
      client: MockClient((request) async => http.Response('down', 503)),
    );
    await expectLater(
      PauselockClient.getGlobalStats(),
      throwsA(isA<ApiException>()),
    );

    PauselockClient.initialize(
      'http://localhost:8080',
      client: MockClient((request) async => http.Response('not-json', 200)),
    );
    await expectLater(
      PauselockClient.getGlobalStats(),
      throwsA(isA<ApiException>()),
    );
  });

  test('stalled HTTP requests time out', () async {
    PauselockClient.initialize(
      'http://localhost:8080',
      client: MockClient(
        (request) => Completer<http.Response>().future,
      ),
    );
    await expectLater(
      PauselockClient.getGlobalStats()
          .timeout(const Duration(seconds: 20)),
      throwsA(isA<ApiException>()),
    );
  }, timeout: const Timeout(Duration(seconds: 25)));
}
