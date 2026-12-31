import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pauselock_app/src/services/auth_service.dart';
import 'package:pauselock_app/src/services/local_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalStorageService.initialize();
    AuthService.resetForTesting();
  });

  tearDown(AuthService.resetForTesting);

  test('registration persists token and user in browser storage', () async {
    AuthService.configureForTesting(
      uriBuilder: (path) => Uri.parse('http://test.local$path'),
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/auth/register');
        return http.Response(
          jsonEncode({
            'user': {'id': 1, 'username': 'newuser', 'role': 'user'},
            'token': {'token': 'secret-token'},
          }),
          200,
        );
      }),
    );

    final result = await AuthService.register(
      'new@example.com',
      'newuser',
      'a secure password',
    );
    expect(result['error'], isNull);
    expect(AuthService.isLoggedIn, isTrue);
    expect(LocalStorageService.getAuthToken(), 'secret-token');
    expect(LocalStorageService.getAuthUser()?['username'], 'newuser');
  });

  test('server validation error is preserved without leaking transport details',
      () async {
    AuthService.configureForTesting(
      uriBuilder: (path) => Uri.parse('http://test.local$path'),
      client: MockClient((request) async => http.Response(
            jsonEncode({'error': 'Username has an invalid format'}),
            400,
          )),
    );
    final result = await AuthService.register(
      'new@example.com',
      'bad username',
      'a secure password',
    );
    expect(result['error'], 'Username has an invalid format');
    expect(result['statusCode'], 400);
    expect(result['error'], isNot(contains('ClientException')));
  });

  test('401 clears auth state and persisted credentials', () async {
    await LocalStorageService.saveAuthToken('expired');
    await LocalStorageService.saveAuthUser({'id': 1, 'username': 'user'});
    AuthService.initialize();
    AuthService.configureForTesting(
      uriBuilder: (path) => Uri.parse('http://test.local$path'),
      client: MockClient((request) async => http.Response(
            jsonEncode({'error': 'Not authenticated'}),
            401,
          )),
    );

    final result = await AuthService.refreshProfile();
    expect(result, isNull);
    expect(AuthService.isLoggedIn, isFalse);
    expect(LocalStorageService.getAuthToken(), isNull);
    expect(LocalStorageService.getAuthUser(), isNull);
  });

  test('rate limit response preserves retry metadata', () async {
    AuthService.configureForTesting(
      uriBuilder: (path) => Uri.parse('http://test.local$path'),
      client: MockClient((request) async => http.Response(
            jsonEncode({'error': 'Too many requests. Try again later.'}),
            429,
            headers: {'Retry-After': '60'},
          )),
    );
    final result = await AuthService.login('user', 'incorrect');
    expect(result['statusCode'], 429);
    expect(result['retryAfter'], 60);
  });

  test('announcement errors preserve the live server message', () async {
    AuthService.configureForTesting(
      uriBuilder: (path) => Uri.parse('http://test.local$path'),
      client: MockClient((request) async => http.Response(
            jsonEncode({'error': 'Live data unavailable'}),
            502,
          )),
    );
    expect((await AuthService.createAnnouncement('Test', 'info'))['error'],
        'Live data unavailable');
  });
}
