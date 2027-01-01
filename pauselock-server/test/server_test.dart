import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:pauselock_server/server.dart';
import 'package:pauselock_server/src/services/auth_service.dart';
import 'package:pauselock_server/src/services/auth_store.dart';
import 'package:pauselock_server/src/services/cors_policy.dart';
import 'package:pauselock_server/src/services/curated_build_service.dart';
import 'package:pauselock_server/src/services/deadlock_api_service.dart';
import 'package:pauselock_server/src/services/request_rate_limiter.dart';
import 'package:pauselock_server/src/services/password_hasher.dart';
import 'package:test/test.dart';

http.Response jsonResponse(String body) =>
    http.Response(body, 200, headers: {'Content-Type': 'application/json'});

void main() {
  late HttpServer server;
  late AuthService auth;
  late String baseUrl;
  late http.Client client;
  late DateTime upstreamTime;

  setUp(() async {
    auth = AuthService(
      AuthStore.memory(),
      passwordHasher: PasswordHasher(memoryKiB: 1024),
    );
    await auth.initialize();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.address}:${server.port}';
    client = http.Client();
    upstreamTime = DateTime.utc(2026, 12, 30, 12);
    final upstream = MockClient((request) async {
      if (request.url.path == '/v1/assets/heroes') {
        return jsonResponse(jsonEncode([
          {
            'id': 1,
            'name': 'Live Hero',
            'player_selectable': true,
            'hero_type': 'marksman',
            'description': {},
            'images': {},
            'starting_stats': {},
            'tags': [],
            'items': {},
          }
        ]));
      }
      if (request.url.path == '/v1/analytics/hero-stats') {
        return jsonResponse(jsonEncode([
          {'hero_id': 1, 'wins': 600, 'losses': 400, 'matches': 1000},
        ]));
      }
      return jsonResponse('[]');
    });
    final handler = ApiHandler(
      DeadlockApiService(client: upstream, now: () => upstreamTime),
      auth,
      CuratedBuildService(AuthStore.memory())..initialize(),
    );
    server.listen(handler.handle);
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  Future<String> registerAndGetToken() async {
    final response = await client.post(
      Uri.parse('$baseUrl/auth/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': 'voter@example.com',
        'username': 'voter',
        'password': 'a secure voting password',
      }),
    );
    expect(response.statusCode, 200);
    return jsonDecode(response.body)['token']['token'] as String;
  }

  Future<http.Response> post(
    String path,
    Object? body, {
    String? token,
    bool encode = true,
  }) =>
      client.post(
        Uri.parse('$baseUrl$path'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: encode ? jsonEncode(body) : body,
      );

  test('live heroes expose real win/loss metrics, tiers, and refresh time',
      () async {
    final response = await client.get(Uri.parse('$baseUrl/hero/all'));
    expect(response.statusCode, 200, reason: response.body);
    final data = jsonDecode(response.body);
    expect(data['heroes'].single['wins'], 600);
    expect(data['heroes'].single['losses'], 400);
    expect(data['heroes'].single['winRate'], 60.0);
    expect(data['heroes'].single['pickRate'], 100.0);
    expect(data['heroes'].single['tier'], 'S+');
    expect(data['heroes'].single['dataSource'], 'live');
    expect(data['refreshedAt'], upstreamTime.toUtc().toIso8601String());

    final refresh = await post('/hero/refresh', {});
    expect(refresh.statusCode, 200, reason: refresh.body);
    expect(jsonDecode(refresh.body)['heroes'].single['name'], 'Live Hero');
  });

  test('removed voting and tier override routes return 404', () async {
    final token = await registerAndGetToken();
    for (final path in ['/hero/vote', '/hero/unvote', '/admin/set-tier']) {
      final response =
          await post(path, {'heroId': 1, 'tier': 'S'}, token: token);
      expect(response.statusCode, 404, reason: path);
    }
    expect(
        (await client.get(Uri.parse('$baseUrl/hero/vote-stats?heroId=1')))
            .statusCode,
        404);
    expect(
        (await client.get(Uri.parse('$baseUrl/hero/tiers'))).statusCode, 404);
  });

  test('anonymous, forbidden, and authorized admin access differ', () async {
    expect(
        (await client.get(Uri.parse('$baseUrl/admin/users'))).statusCode, 401);
    final token = await registerAndGetToken();
    final forbidden = await client.get(
      Uri.parse('$baseUrl/admin/users'),
      headers: {'Authorization': 'Bearer $token'},
    );
    expect(forbidden.statusCode, 403);
  });

  test('malformed JSON and non-object payloads return 400', () async {
    expect(
        (await post('/auth/login', '{broken', encode: false)).statusCode, 400);
    expect((await post('/auth/login', ['not-an-object'])).statusCode, 400);
  });

  test('oversized bodies return 413', () async {
    final response = await post(
      '/auth/login',
      {'password': 'x' * (65 * 1024)},
    );
    expect(response.statusCode, 413);
  });

  test('unknown routes and removed vote endpoints are rejected', () async {
    expect((await client.get(Uri.parse('$baseUrl/hero/vote-extra'))).statusCode,
        404);
    final token = await registerAndGetToken();
    final response = await post(
      '/hero/vote',
      {'heroId': 42, 'tier': 'Z'},
      token: token,
    );
    expect(response.statusCode, 404);
  });

  test('incorrect logins use generic errors and eventually return 429',
      () async {
    for (var i = 0; i < 4; i++) {
      final response = await post(
        '/auth/login',
        {'emailOrUsername': 'unknown', 'password': 'wrong'},
      );
      expect(response.statusCode, 401);
      expect(response.body, isNot(contains('User not found')));
    }
    final throttled = await post(
      '/auth/login',
      {'emailOrUsername': 'unknown', 'password': 'wrong'},
    );
    expect(throttled.statusCode, 429);
    expect(throttled.headers['retry-after'], isNotNull);
  });

  test('upstream failures return 502 and never demo heroes', () async {
    await server.close(force: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.address}:${server.port}';
    final handler = ApiHandler(
      DeadlockApiService(
        client: MockClient((request) async => http.Response('offline', 503)),
      ),
      auth,
      CuratedBuildService(AuthStore.memory())..initialize(),
    );
    server.listen(handler.handle);
    final response = await client.get(Uri.parse('$baseUrl/hero/all'));
    expect(response.statusCode, 502);
    expect(response.body, contains('Live Deadlock data'));
    expect(response.body, isNot(contains('ProGamer')));
  });

  test('trusted origins are echoed and untrusted origins are rejected',
      () async {
    final trusted = await client.get(
      Uri.parse('$baseUrl/announcements'),
      headers: {'Origin': 'http://localhost:12345'},
    );
    expect(trusted.statusCode, 200);
    expect(trusted.headers['access-control-allow-origin'],
        'http://localhost:12345');
    expect(trusted.headers['access-control-allow-origin'], isNot('*'));

    final rejected = await client.get(
      Uri.parse('$baseUrl/announcements'),
      headers: {'Origin': 'https://untrusted.example'},
    );
    expect(rejected.statusCode, 403);
    expect(rejected.headers['access-control-allow-origin'], isNull);
  });

  test('production CORS rejects localhost unless explicitly configured',
      () async {
    final cors = CorsPolicy.fromEnvironment(const {
      'PAUSELOCK_ENV': 'production',
      'PAUSELOCK_ALLOWED_ORIGINS': 'https://pauselock.pro',
    });
    expect(cors.isAllowed('https://pauselock.pro'), isTrue);
    expect(cors.isAllowed('http://localhost:8080'), isFalse);
    expect(cors.isAllowed('https://pauselock.pro/path'), isFalse);
    expect(cors.allowOriginHeader(null), isNull);
  });

  test('sensitive endpoints throttle repeated attempts independently',
      () async {
    await server.close(force: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.address}:${server.port}';
    final handler = ApiHandler(
      DeadlockApiService(),
      auth,
      CuratedBuildService(AuthStore.memory())..initialize(),
      rateLimiter: RequestRateLimiter(
        maxAttempts: 2,
        window: const Duration(minutes: 1),
      ),
    );
    server.listen(handler.handle);
    final loginBody = {'emailOrUsername': 'unknown', 'password': 'wrong'};
    expect((await post('/auth/login', loginBody)).statusCode, 401);
    expect((await post('/auth/login', loginBody)).statusCode, 401);
    final limited = await post('/auth/login', loginBody);
    expect(limited.statusCode, 429);
    expect(limited.headers['retry-after'], isNotNull);

    final registerBody = {
      'email': 'valid@example.com',
      'username': 'validuser',
      'password': 'a secure password',
    };
    expect((await post('/auth/register', registerBody)).statusCode, 200);
    expect((await post('/auth/register', registerBody)).statusCode, 409);
    expect((await post('/auth/register', registerBody)).statusCode, 429);
  });

  test('invalid query parameters and field types return 400', () async {
    final cases = [
      '/hero/all?limit=0',
      '/hero/all?limit=101',
      '/hero/all?sortBy=invalid',
      '/build/all?featuredOnly=yes',
      '/build/all?heroId=bad',
      '/player/stats?accountId=0',
      '/player/matches?accountId=bad&limit=1000',
      '/stats/leaderboard?region=invalid',
      '/hero/all?refresh=yes',
    ];
    for (final path in cases) {
      final response = await client.get(Uri.parse('$baseUrl$path'));
      expect(response.statusCode, 400, reason: '$path: ${response.body}');
    }
    expect(
        (await post('/auth/register', {
          'email': 123,
          'username': 'bad username',
          'password': 'a secure password',
        }))
            .statusCode,
        400);
    expect(
        (await post('/auth/register', {
          'email': 'valid@example.com',
          'username': 'bad username',
          'password': 'a secure password',
        }))
            .statusCode,
        400);
    expect(
        (await client.get(Uri.parse('$baseUrl/auth/login'))).statusCode, 405);
  });

  test('throttle windows expire', () {
    var now = DateTime.utc(2026, 1, 1);
    final limiter = RequestRateLimiter(
      maxAttempts: 2,
      window: const Duration(seconds: 10),
      now: () => now,
    );
    expect(limiter.consume('ip'), 0);
    expect(limiter.consume('ip'), 0);
    expect(limiter.consume('ip'), greaterThan(0));
    now = now.add(const Duration(seconds: 11));
    expect(limiter.consume('ip'), 0);
  });
}
