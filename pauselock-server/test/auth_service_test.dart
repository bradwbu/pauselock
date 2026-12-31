import 'dart:convert';
import 'dart:io';

import 'package:pauselock_server/src/services/auth_service.dart';
import 'package:pauselock_server/src/services/auth_store.dart';
import 'package:pauselock_server/src/services/login_rate_limiter.dart';
import 'package:pauselock_server/src/services/password_hasher.dart';
import 'package:test/test.dart';

void main() {
  AuthService service(AuthStore store,
          {Map<String, String> environment = const {}}) =>
      AuthService(
        store,
        environment: environment,
        passwordHasher: PasswordHasher(memoryKiB: 1024),
      );

  test('no default administrator is created without a configured secret',
      () async {
    final store = AuthStore.memory();
    final auth = service(store);
    await auth.initialize();

    expect(auth.listUsers(), isEmpty);
    final result = await auth.login('admin', 'admin123');
    expect(result['statusCode'], 401);
    expect(result['error'], 'Invalid credentials');
  });

  test('configured bootstrap uses Argon2 and supports login', () async {
    final store = AuthStore.memory();
    final auth = service(store, environment: {
      'PAUSELOCK_ADMIN_PASSWORD': 'a secure bootstrap password',
    });
    await auth.initialize();

    expect(auth.listUsers().single['role'], 'admin');
    expect(store.memory!['users'].single['passwordHash'],
        startsWith('argon2id-v1'));
    final result = await auth.login('admin', 'a secure bootstrap password');
    expect(result['token'], isNotNull);
    expect(store.memory!['users'].single['passwordHash'],
        isNot(contains('a secure bootstrap password')));
  });

  test('legacy password migrates after successful login', () async {
    final store = AuthStore.memory();
    store.memory!['users'] = [
      {
        'id': 1,
        'email': 'old@example.com',
        'username': 'olduser',
        'passwordHash': PasswordHasher.legacySha256('legacy-password'),
        'role': 'user',
      }
    ];
    final auth = service(store);
    await auth.initialize();

    final result = await auth.login('OLDUSER', 'legacy-password');
    expect(result['token'], isNotNull);
    final storedHash = store.memory!['users'].single['passwordHash'] as String;
    expect(storedHash, startsWith('argon2id-v1'));
    expect(storedHash, isNot(PasswordHasher.legacySha256('legacy-password')));
  });

  test('unchanged historical default admin is disabled and sessions rejected',
      () async {
    final store = AuthStore.memory();
    store.memory!['users'] = [
      {
        'id': 1,
        'email': 'admin@pauselock.pro',
        'username': 'admin',
        'passwordHash': PasswordHasher.legacySha256('admin123'),
        'role': 'admin',
      }
    ];
    store.memory!['tokens'] = [
      {
        'token': 'existing-token',
        'userId': 1,
        'role': 'admin',
        'expiresAt':
            DateTime.now().add(const Duration(days: 1)).toIso8601String(),
      }
    ];
    final auth = service(store);
    await auth.initialize();

    expect(auth.listUsers().single['isActive'], isFalse);
    expect(auth.validateToken('existing-token'), isNull);
    final result = await auth.login('admin', 'admin123');
    expect(result['statusCode'], 401);
    expect(result['error'], 'Invalid credentials');
  });

  test('login throttles repeated failures and clears on success', () async {
    final now = DateTime.utc(2026, 1, 1);
    final limiter = LoginRateLimiter(
      maxAttempts: 2,
      lockout: const Duration(minutes: 10),
      now: () => now,
    );
    expect(limiter.retryAfterSeconds('user'), 0);
    expect(limiter.recordFailure('user'), 0);
    expect(limiter.recordFailure('user'), 600);
    expect(limiter.retryAfterSeconds('user'), 600);
    limiter.recordSuccess('user');
    expect(limiter.retryAfterSeconds('user'), 0);
  });

  test('role updates persist and final administrator is protected', () async {
    final store = AuthStore.memory();
    final auth = service(store, environment: {
      'PAUSELOCK_ADMIN_PASSWORD': 'a secure bootstrap password',
    });
    await auth.initialize();
    final registration = await auth.register(
        'second@example.com', 'second', 'another secure password');
    final admin = auth.getUserById(1)!;
    final secondId = registration['user']['id'] as int;

    expect(await auth.updateUserRole(secondId, 'moderator', admin), isTrue);
    expect(store.memory!['users'][1]['role'], 'moderator');
    expect(await auth.updateUserRole(1, 'user', admin), isFalse);
    expect(await auth.deleteUser(1, admin), isFalse);
    expect(await auth.updateUserRole(secondId, 'owner', admin), isFalse);
  });

  test('concurrent registrations preserve unique usernames and IDs', () async {
    final auth = service(AuthStore.memory());
    await auth.initialize();
    final results = await Future.wait([
      auth.register('same@example.com', 'sameuser', 'first secure password'),
      auth.register('same@example.com', 'sameuser', 'second secure password'),
    ]);

    expect(results.where((result) => result['token'] != null).length, 1);
    expect(results.where((result) => result['statusCode'] == 409).length, 1);
    expect(auth.listUsers(), hasLength(1));
  });

  test('concurrent storage writes keep valid JSON and remove temp files',
      () async {
    final directory = await Directory.systemTemp.createTemp('pauselock-test-');
    addTearDown(() => directory.delete(recursive: true));
    final store = AuthStore(directory: directory.path);
    await store.acquireProcessLock();
    addTearDown(store.close);
    await Future.wait([
      for (var i = 0; i < 10; i++) store.write('data', {'write': i}),
    ]);

    final files = directory.listSync();
    expect(files.where((entity) => entity.path.endsWith('.tmp')), isEmpty);
    final data = store.read('data');
    expect(data, isA<Map>());
    expect((data as Map)['write'], greaterThanOrEqualTo(0));
  });

  test('file persistence is atomic and reloadable', () async {
    final directory = await Directory.systemTemp.createTemp('pauselock-test-');
    addTearDown(() => directory.delete(recursive: true));
    final store = AuthStore(directory: directory.path);
    await store.write('users', [
      {'id': 1, 'username': 'persisted'}
    ]);

    expect(store.read('users'), [
      {'id': 1, 'username': 'persisted'}
    ]);
    expect(
        jsonDecode(File('${directory.path}${Platform.pathSeparator}users.json')
            .readAsStringSync()),
        isA<List>());
    expect(
        Directory(directory.path)
            .listSync()
            .where((entity) => entity.path.endsWith('.tmp')),
        isEmpty);
  });
}
