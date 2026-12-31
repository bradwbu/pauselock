import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'dart:typed_data';

import 'package:pauselock_server/src/generated/protocol.dart';
import 'package:pauselock_server/src/services/auth_store.dart';
import 'package:pauselock_server/src/services/login_rate_limiter.dart';
import 'package:pauselock_server/src/services/password_hasher.dart';

class AuthService {
  AuthService._() : this(AuthStore(), environment: Platform.environment);

  AuthService(
    this._store, {
    Map<String, String> environment = const {},
    PasswordHasher? passwordHasher,
    LoginRateLimiter? loginRateLimiter,
  })  : _environment = environment,
        _passwordHasher = passwordHasher ?? PasswordHasher(),
        _loginRateLimiter = loginRateLimiter ?? LoginRateLimiter();

  static final AuthService instance = AuthService._();

  final AuthStore _store;
  final Map<String, String> _environment;
  final PasswordHasher _passwordHasher;
  final LoginRateLimiter _loginRateLimiter;
  Future<void> _mutationQueue = Future<void>.value();
  final List<UserAccount> _users = [];
  final Map<String, AuthToken> _tokens = {};
  final List<Map<String, dynamic>> _announcements = [];
  int _nextUserId = 1;
  bool _initialized = false;

  static const validTiers = {'S+', 'S', 'A', 'B', 'C'};
  static const validRoles = {'admin', 'moderator', 'user'};

  Future<void> initialize() async {
    if (_initialized) return;
    _loadUsers();
    _loadTokens();
    _loadAnnouncements();
    await _disableUnchangedDefaultAdmin();
    if (_users.isEmpty) await _bootstrapAdmin();
    const announcement =
        'Pauselock is currently under development and is subject to change at any time. Hero tiers are strictly based on win/lose rates and are not of personal opinion.';
    final systemAnnouncement = _announcements
        .where((entry) => entry['createdBy'] == 'system')
        .firstOrNull;
    if (systemAnnouncement == null) {
      await createAnnouncement(announcement, 'info', 'system');
    } else if (systemAnnouncement['message'] != announcement) {
      await updateAnnouncement(systemAnnouncement['id'] as int,
          message: announcement);
    }
    _initialized = true;
  }

  Future<void> _bootstrapAdmin() async {
    final password = _environment['PAUSELOCK_ADMIN_PASSWORD'] ?? '';
    if (password.length < 12) {
      stdout.writeln(
        'No administrator was created. Set PAUSELOCK_ADMIN_PASSWORD '
        '(at least 12 characters) to bootstrap the first administrator.',
      );
      return;
    }
    await _createUser(
      _environment['PAUSELOCK_ADMIN_EMAIL'] ?? 'admin@pauselock.local',
      _environment['PAUSELOCK_ADMIN_USERNAME'] ?? 'admin',
      await _passwordHasher.hash(password),
      role: 'admin',
    );
    stdout.writeln('Created the configured initial administrator.');
  }

  Future<void> _disableUnchangedDefaultAdmin() async {
    final defaultHash = PasswordHasher.legacySha256('admin123');
    var changed = false;
    for (final user in _users) {
      if (user.username == 'admin' &&
          user.email == 'admin@pauselock.pro' &&
          user.passwordHash == defaultHash) {
        user.isActive = false;
        changed = true;
      }
    }
    if (changed) {
      await _saveUsers();
      stdout.writeln(
        'Disabled the unchanged default administrator. Configure a new '
        'administrator password before using this deployment.',
      );
    }
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final operation = _mutationQueue.then((_) => action());
    _mutationQueue = operation.then((_) {}, onError: (_) {});
    return operation;
  }

  String _generateToken() {
    final random = Random.secure();
    final bytes =
        Uint8List.fromList(List.generate(32, (_) => random.nextInt(256)));
    return base64Url.encode(bytes);
  }

  Future<UserAccount?> _createUser(
      String email, String username, String passwordHash,
      {String role = 'user',
      String firstName = '',
      String lastName = ''}) async {
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedUsername = username.trim().toLowerCase();
    final exists = _users.any((u) =>
        u.email.toLowerCase() == normalizedEmail ||
        u.username.toLowerCase() == normalizedUsername);
    if (exists) return null;
    final user = UserAccount(
      id: _nextUserId++,
      email: email.trim(),
      username: username.trim(),
      passwordHash: passwordHash,
      role: role,
      firstName: firstName.trim(),
      lastName: lastName.trim(),
    );
    _users.add(user);
    await _saveUsers();
    return user;
  }

  Future<Map<String, dynamic>> register(
          String email, String username, String password,
          {String firstName = '', String lastName = ''}) =>
      _serialized(() => _register(
            email,
            username,
            password,
            firstName: firstName,
            lastName: lastName,
          ));

  Future<Map<String, dynamic>> _register(
      String email, String username, String password,
      {String firstName = '', String lastName = ''}) async {
    if (email.trim().isEmpty || username.trim().isEmpty || password.isEmpty) {
      return {'error': 'All fields are required', 'statusCode': 400};
    }
    if (password.length < 12) {
      return {
        'error': 'Password must be at least 12 characters',
        'statusCode': 400
      };
    }
    if (password.length > 1024) {
      return {'error': 'Password is too long', 'statusCode': 400};
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.trim())) {
      return {'error': 'Invalid email address', 'statusCode': 400};
    }
    final user = await _createUser(
        email, username, await _passwordHasher.hash(password),
        firstName: firstName, lastName: lastName);
    if (user == null) {
      return {'error': 'Email or username already exists', 'statusCode': 409};
    }
    final token = await _createToken(user);
    return {
      'user': user.toSafeJson(),
      'token': token.toJson(),
    };
  }

  Future<Map<String, dynamic>> login(
      String emailOrUsername, String password) async {
    final throttleKey = emailOrUsername.trim().toLowerCase();
    final retryAfter = _loginRateLimiter.retryAfterSeconds(throttleKey);
    if (retryAfter > 0) {
      return {
        'error': 'Too many login attempts. Try again later.',
        'statusCode': 429,
        'retryAfter': retryAfter,
      };
    }
    final user = _users
        .where((u) =>
            u.email.toLowerCase() == throttleKey ||
            u.username.toLowerCase() == throttleKey)
        .firstOrNull;
    final matches = user != null &&
        (PasswordHasher.isLegacySha256(user.passwordHash)
            ? PasswordHasher.verifyLegacySha256(password, user.passwordHash)
            : await _passwordHasher.verify(password, user.passwordHash));
    if (!matches || !user.isActive) {
      final delay = _loginRateLimiter.recordFailure(throttleKey);
      return {
        'error': 'Invalid credentials',
        'statusCode': delay > 0 ? 429 : 401,
        if (delay > 0) 'retryAfter': delay,
      };
    }
    if (PasswordHasher.isLegacySha256(user.passwordHash)) {
      user.passwordHash = await _passwordHasher.hash(password);
    }
    user.lastLogin = DateTime.now();
    await _saveUsers();
    _loginRateLimiter.recordSuccess(throttleKey);
    final token = await _createToken(user);
    return {
      'user': user.toSafeJson(),
      'token': token.toJson(),
    };
  }

  Future<AuthToken> _createToken(UserAccount user) async {
    final tokenStr = _generateToken();
    final token = AuthToken(
      token: tokenStr,
      userId: user.id,
      role: user.role,
    );
    _tokens[tokenStr] = token;
    await _saveTokens();
    return token;
  }

  UserAccount? validateToken(String? tokenStr) {
    if (tokenStr == null || tokenStr.isEmpty) return null;
    final token = _tokens[tokenStr];
    if (token == null || token.isExpired) {
      if (token != null) _tokens.remove(tokenStr);
      return null;
    }
    final user = _users.where((u) => u.id == token.userId).firstOrNull;
    return user != null && user.isActive ? user : null;
  }

  bool isAdmin(UserAccount? user) =>
      user != null && (user.role == 'admin' || user.role == 'moderator');

  bool isAdminRole(UserAccount? user) => user != null && user.role == 'admin';

  Future<void> logout(String tokenStr) async {
    _tokens.remove(tokenStr);
    await _saveTokens();
  }

  UserAccount? getUserById(int id) =>
      _users.where((user) => user.id == id).firstOrNull;

  List<Map<String, dynamic>> listUsers() {
    return _users.map((u) => u.toSafeJson()).toList();
  }

  Future<bool> updateUserRole(
      int userId, String role, UserAccount? admin) async {
    if (!isAdminRole(admin) || !validRoles.contains(role)) return false;
    final user = getUserById(userId);
    if (user == null || _isLastAdmin(user) && role != 'admin') return false;
    user.role = role;
    await _saveUsers();
    return true;
  }

  Future<bool> deleteUser(int userId, UserAccount? admin) async {
    if (!isAdminRole(admin)) return false;
    final user = getUserById(userId);
    if (user == null || _isLastAdmin(user)) return false;
    _users.removeWhere((u) => u.id == userId);
    _tokens.removeWhere((_, t) => t.userId == userId);
    await _saveUsers();
    await _saveTokens();
    return true;
  }

  bool _isLastAdmin(UserAccount user) =>
      user.role == 'admin' &&
      _users.where((u) => u.role == 'admin' && u.isActive).length == 1;

  Map<String, dynamic> getProfile(UserAccount user) {
    return user.toSafeJson();
  }

  Future<Map<String, dynamic>> updateProfile(UserAccount user,
      {String? username,
      String? email,
      String? firstName,
      String? lastName}) async {
    if (username != null) {
      final normalized = username.trim().toLowerCase();
      final nameExists = _users.any(
          (u) => u.username.toLowerCase() == normalized && u.id != user.id);
      if (nameExists) {
        return {'error': 'Username already taken', 'statusCode': 409};
      }
      user.username = username.trim();
    }
    if (email != null) {
      final normalized = email.trim().toLowerCase();
      final emailExists = _users
          .any((u) => u.email.toLowerCase() == normalized && u.id != user.id);
      if (emailExists) {
        return {'error': 'Email already in use', 'statusCode': 409};
      }
      user.email = email.trim();
    }
    if (firstName != null) user.firstName = firstName.trim();
    if (lastName != null) user.lastName = lastName.trim();
    await _saveUsers();
    return user.toSafeJson();
  }

  Future<Map<String, dynamic>> changePassword(
      UserAccount user, String oldPassword, String newPassword) async {
    final matches = PasswordHasher.isLegacySha256(user.passwordHash)
        ? PasswordHasher.verifyLegacySha256(oldPassword, user.passwordHash)
        : await _passwordHasher.verify(oldPassword, user.passwordHash);
    if (!matches) {
      return {'error': 'Current password is incorrect', 'statusCode': 401};
    }
    if (newPassword.length < 12) {
      return {
        'error': 'New password must be at least 12 characters',
        'statusCode': 400
      };
    }
    if (newPassword.length > 1024) {
      return {'error': 'New password is too long', 'statusCode': 400};
    }
    user.passwordHash = await _passwordHasher.hash(newPassword);
    await _saveUsers();
    return {'success': true, 'message': 'Password updated'};
  }

  Future<Map<String, dynamic>> linkSteamAccount(
      UserAccount user, int steamAccountId) async {
    final alreadyLinked = _users
        .any((u) => u.steamAccountId == steamAccountId && u.id != user.id);
    if (alreadyLinked) {
      return {
        'error': 'This Steam account is already linked to another user',
        'statusCode': 409
      };
    }
    user.steamAccountId = steamAccountId;
    await _saveUsers();
    return {'success': true, 'steamAccountId': steamAccountId};
  }

  Future<Map<String, dynamic>> unlinkSteamAccount(UserAccount user) async {
    user.steamAccountId = null;
    await _saveUsers();
    return {'success': true};
  }

  Map<String, dynamic>? getPublicProfile(int userId) {
    final user = getUserById(userId);
    if (user == null) return null;
    return {
      'id': user.id,
      'username': user.username,
      'firstName': user.firstName,
      'lastName': user.lastName,
      'steamAccountId': user.steamAccountId,
      'avatarUrl': user.avatarUrl,
      'role': user.role,
      'createdAt': user.createdAt.toIso8601String(),
    };
  }

  Future<bool> updateAvatarUrl(int userId, String? avatarUrl) async {
    final user = getUserById(userId);
    if (user == null) return false;
    user.avatarUrl = avatarUrl;
    await _saveUsers();
    return true;
  }

  void _loadUsers() {
    final data = _store.read('users');
    if (data is! List) return;
    for (final u in data) {
      if (u is! Map) continue;
      final user = UserAccount(
        id: u['id'] ?? 0,
        email: u['email'] ?? '',
        username: u['username'] ?? '',
        passwordHash: u['passwordHash'] ?? '',
        role: u['role'] ?? 'user',
        firstName: u['firstName'] ?? '',
        lastName: u['lastName'] ?? '',
        steamAccountId: u['steamAccountId'],
        avatarUrl: u['avatarUrl'],
        isActive: u['isActive'] ?? true,
        lastLogin: DateTime.tryParse('${u['lastLogin']}'),
      );
      _users.add(user);
      if (user.id >= _nextUserId) _nextUserId = user.id + 1;
    }
  }

  Future<void> _saveUsers() => _store.write('users', [
        for (final user in _users)
          {
            ...user.toSafeJson(),
            'passwordHash': user.passwordHash,
          },
      ]);

  void _loadTokens() {
    final data = _store.read('tokens');
    if (data is! List) return;
    for (final t in data) {
      if (t is! Map) continue;
      final expiresAt = DateTime.tryParse('${t['expiresAt']}');
      if (expiresAt == null || expiresAt.isBefore(DateTime.now())) continue;
      final token = AuthToken(
        token: t['token'] ?? '',
        userId: t['userId'] ?? 0,
        role: t['role'] ?? 'user',
        expiresAt: expiresAt,
      );
      _tokens[token.token] = token;
    }
  }

  Future<void> _saveTokens() => _store.write('tokens', [
        for (final token in _tokens.values.where((token) => !token.isExpired))
          token.toJson(),
      ]);

  List<Map<String, dynamic>> getAnnouncements() {
    return _announcements.where((a) => a['enabled'] == true).toList();
  }

  List<Map<String, dynamic>> getAllAnnouncements() {
    return List.from(_announcements);
  }

  Map<String, dynamic>? getAnnouncement(int id) =>
      _announcements.where((a) => a['id'] == id).firstOrNull;

  Future<Map<String, dynamic>> createAnnouncement(
      String message, String? type, String createdBy) async {
    final id = _announcements.fold<int>(0, (max, a) {
          final id = a['id'] as int? ?? 0;
          return id > max ? id : max;
        }) +
        1;
    final announcement = {
      'id': id,
      'message': message,
      'type': type ?? 'info',
      'enabled': true,
      'createdAt': DateTime.now().toIso8601String(),
      'createdBy': createdBy,
    };
    _announcements.add(announcement);
    await _saveAnnouncements();
    return announcement;
  }

  Future<Map<String, dynamic>?> updateAnnouncement(int id,
      {String? message, String? type, bool? enabled}) async {
    final idx = _announcements.indexWhere((a) => a['id'] == id);
    if (idx == -1) return null;
    if (message != null) _announcements[idx]['message'] = message;
    if (type != null) _announcements[idx]['type'] = type;
    if (enabled != null) _announcements[idx]['enabled'] = enabled;
    _announcements[idx]['updatedAt'] = DateTime.now().toIso8601String();
    await _saveAnnouncements();
    return _announcements[idx];
  }

  Future<bool> deleteAnnouncement(int id) async {
    _announcements.removeWhere((a) => a['id'] == id);
    await _saveAnnouncements();
    return true;
  }

  void _loadAnnouncements() {
    final data = _store.read('announcements');
    if (data is! List) return;
    for (final a in data) {
      if (a is Map) _announcements.add(Map<String, dynamic>.from(a));
    }
  }

  Future<void> _saveAnnouncements() =>
      _store.write('announcements', _announcements);


}
