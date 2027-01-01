import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pauselock_server/src/api_exception.dart';
import 'package:pauselock_server/src/request_validation.dart';
import 'package:pauselock_server/src/services/cors_policy.dart';
import 'package:pauselock_server/src/services/request_rate_limiter.dart';
import 'package:pauselock_server/src/generated/protocol.dart';
import 'package:pauselock_server/src/services/deadlock_api_service.dart';
import 'package:pauselock_server/src/services/auth_service.dart';
import 'package:pauselock_server/src/services/auth_store.dart';
import 'package:pauselock_server/src/services/curated_build_service.dart';

const _maxBodyBytes = 64 * 1024;
const _maxCuratedDocumentBytes = 2 * 1024 * 1024;

Future<void> run(List<String> args) async {
  final store = AuthStore();
  await store.acquireProcessLock();
  final curatedBuilds = CuratedBuildService(store);
  await curatedBuilds.initialize();
  HttpServer? server;
  try {
    final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
    final handler = ApiHandler(
      DeadlockApiService(),
      AuthService(store, environment: Platform.environment),
      curatedBuilds,
      cors: CorsPolicy.fromEnvironment(Platform.environment),
      trustProxyHeaders:
          Platform.environment['PAUSELOCK_TRUST_PROXY'] == 'true',
    );
    await handler.auth.initialize();
    final bindAddress = Platform.environment['PAUSELOCK_BIND_ADDRESS'];
    server = await HttpServer.bind(
      bindAddress == null || bindAddress.isEmpty
          ? InternetAddress.anyIPv4
          : InternetAddress(bindAddress),
      port,
    );
    stdout.writeln('Pauselock API listening on http://localhost:$port');

    Future<void> shutdown(ProcessSignal signal) async {
      await server?.close(force: true);
    }

    final subscriptions = [
      ProcessSignal.sigint.watch().listen(shutdown),
      if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(shutdown),
    ];
    try {
      await for (final request in server) {
        await handler.handle(request);
      }
    } finally {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    }
  } finally {
    await store.close();
  }
}

DateTime? _latestFetchTime(Iterable<DateTime?> times) {
  final actual = times.whereType<DateTime>().toList();
  if (actual.isEmpty) return null;
  return actual.reduce((a, b) => a.isAfter(b) ? a : b);
}

class ApiHandler {
  ApiHandler(
    this.deadlockApi,
    this.auth,
    this.curatedBuilds, {
    CorsPolicy? cors,
    RequestRateLimiter? rateLimiter,
    this.trustProxyHeaders = false,
  })  : cors = cors ?? CorsPolicy(),
        _rateLimiter = rateLimiter ??
            RequestRateLimiter(
              maxAttempts: 30,
              window: const Duration(minutes: 10),
            );

  final DeadlockApiService deadlockApi;
  final AuthService auth;
  final CuratedBuildService curatedBuilds;
  final CorsPolicy cors;
  final RequestRateLimiter _rateLimiter;
  final bool trustProxyHeaders;

  static const _sensitiveRoutes = {
    '/auth/login',
    '/auth/register',
    '/auth/update-profile',
    '/auth/link-steam',
    '/auth/unlink-steam',
    '/auth/change-password',
    '/admin/update-role',
    '/admin/delete-user',
    '/admin/announcements/create',
    '/admin/announcements/update',
    '/admin/announcements/delete',
    '/admin/curated-builds',
  };

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..contentType = ContentType.json
      ..set('Vary', 'Origin')
      ..set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
      ..set('Access-Control-Allow-Headers', 'Content-Type, Authorization')
      ..set('Access-Control-Max-Age', '600')
      ..set('X-Content-Type-Options', 'nosniff');
    final allowedOrigin = cors.allowOriginHeader(
      request.headers.value('Origin'),
    );
    if (allowedOrigin != null) {
      response.headers.set('Access-Control-Allow-Origin', allowedOrigin);
    }

    try {
      if (!cors.isAllowed(request.headers.value('Origin'))) {
        throw const ApiException(HttpStatus.forbidden, 'Origin is not allowed');
      }
      if (_sensitiveRoutes.contains(request.uri.path)) {
        final retryAfter = _rateLimiter.consume(
          '${request.uri.path}:${_clientAddress(request)}',
        );
        if (retryAfter > 0) {
          throw ApiException(
            HttpStatus.tooManyRequests,
            'Too many requests. Try again later.',
            retryAfterSeconds: retryAfter,
          );
        }
      }
      if (request.method == 'OPTIONS') {
        if (request.headers.value('Access-Control-Request-Method') != null &&
            request.headers.value('Origin') == null) {
          throw const ApiException(
            HttpStatus.badRequest,
            'CORS preflight requires an Origin header',
          );
        }
        response.statusCode = HttpStatus.noContent;
        return;
      }

      final parsedBody = await _readBody(request);
      final path = request.uri.path;
      final query = request.uri.queryParameters;
      final authHeader = request.headers.value('Authorization');
      final tokenStr = authHeader == null
          ? null
          : RegExp(r'^Bearer\s+(\S+)$', caseSensitive: false)
              .firstMatch(authHeader)
              ?.group(1);
      final currentUser = auth.validateToken(tokenStr);

      dynamic result;

      switch (path) {
        case '/health':
          result = await deadlockApi.health();
          break;

        case '/auth/register':
          _requirePost(request);
          result = await auth.register(
            requireEmail(parsedBody, 'email'),
            requireUsername(parsedBody, 'username'),
            requireString(
              parsedBody,
              'password',
              minLength: 12,
              maxLength: 1024,
            ),
            firstName: optionalString(
                  parsedBody,
                  'firstName',
                  maxLength: 80,
                ) ??
                '',
            lastName: optionalString(
                  parsedBody,
                  'lastName',
                  maxLength: 80,
                ) ??
                '',
          );
          break;

        case '/auth/login':
          _requirePost(request);
          result = await auth.login(
            requireString(
              parsedBody,
              'emailOrUsername',
              maxLength: 254,
            ),
            requireString(parsedBody, 'password', maxLength: 1024),
          );
          break;

        case '/auth/logout':
          _requirePost(request);
          if (tokenStr != null) await auth.logout(tokenStr);
          result = {'success': true};
          break;

        case '/auth/me':
          _requireUser(currentUser);
          final user = currentUser!;
          result = auth.getProfile(user);
          if (result is Map && user.steamAccountId != null) {
            try {
              final steamData =
                  await deadlockApi.getPlayerStats(user.steamAccountId!);
              if (steamData != null) {
                result['steamPlayerData'] = steamData;
              }
            } catch (_) {}
          }
          break;

        case '/auth/update-profile':
          _requireUser(currentUser);
          _requirePost(request);
          result = await auth.updateProfile(
            currentUser!,
            username: optionalString(
              parsedBody,
              'username',
              maxLength: 32,
              pattern: r'^[A-Za-z0-9_.-]+$',
            ),
            email: parsedBody.containsKey('email')
                ? requireEmail(parsedBody, 'email')
                : null,
            firstName: optionalString(
              parsedBody,
              'firstName',
              maxLength: 80,
            ),
            lastName: optionalString(
              parsedBody,
              'lastName',
              maxLength: 80,
            ),
          );
          break;

        case '/auth/link-steam':
          _requireUser(currentUser);
          _requirePost(request);
          final steamId = _positiveInt(
            parsedBody['steamAccountId'],
            'steamAccountId',
          );
          result = await auth.linkSteamAccount(currentUser!, steamId);
          break;

        case '/auth/unlink-steam':
          _requireUser(currentUser);
          _requirePost(request);
          result = await auth.unlinkSteamAccount(currentUser!);
          break;

        case '/auth/change-password':
          _requireUser(currentUser);
          _requirePost(request);
          result = await auth.changePassword(
            currentUser!,
            requireString(parsedBody, 'oldPassword', maxLength: 1024),
            requireString(
              parsedBody,
              'newPassword',
              minLength: 12,
              maxLength: 1024,
            ),
          );
          break;

        case '/admin/users':
          _requireModerator(currentUser);
          result = auth.listUsers();
          break;

        case '/admin/update-role':
          _requireAdmin(currentUser);
          _requirePost(request);
          final role = '${parsedBody['role'] ?? ''}';
          if (!AuthService.validRoles.contains(role)) {
            throw const ApiException(
                HttpStatus.badRequest, 'Invalid user role');
          }
          final success = await auth.updateUserRole(
            _positiveInt(parsedBody['userId'], 'userId'),
            role,
            currentUser!,
          );
          if (!success) {
            throw const ApiException(
              HttpStatus.conflict,
              'Role update failed; the final administrator cannot be demoted',
            );
          }
          result = {'success': true};

        case '/admin/delete-user':
          _requireAdmin(currentUser);
          _requirePost(request);
          final success = await auth.deleteUser(
            _positiveInt(parsedBody['userId'], 'userId'),
            currentUser!,
          );
          if (!success) {
            throw const ApiException(
              HttpStatus.conflict,
              'User deletion failed; the final administrator cannot be deleted',
            );
          }
          result = {'success': true};

        case '/hero/all':
          final heroes = await deadlockApi.getHeroes(
            limit:
                query.containsKey('limit') ? queryLimit(query, max: 100) : null,
            sortBy: querySort(
              query,
              const {'winRate', 'pickRate', 'popularity', 'banRate'},
            ),
            searchQuery: querySearch(query, 'searchQuery'),
            forceRefresh: queryBoolean(query, 'refresh'),
          );
          result = {
            'heroes': heroes,
            'refreshedAt': _latestFetchTime([
              deadlockApi.lastRefreshedAt(
                deadlockApi.assetsBaseUrl,
                '/v1/assets/heroes',
                {'only_active': 'true'},
              ),
              deadlockApi.lastRefreshedAt(
                deadlockApi.apiBaseUrl,
                '/v1/analytics/hero-stats',
              ),
              deadlockApi.lastRefreshedAt(
                deadlockApi.apiBaseUrl,
                '/v1/analytics/hero-ban-stats',
              ),
            ])?.toUtc().toIso8601String(),
          };
          break;

        case '/hero/meta':
          result = await deadlockApi.getHeroes(
            sortBy: 'pickRate',
            limit: queryLimit(query, fallback: 10, max: 100),
          );
          break;

        case '/hero/refresh':
          _requirePost(request);
          final refreshed = await deadlockApi.getHeroes(forceRefresh: true);
          result = {
            'heroes': refreshed,
            'refreshedAt': _latestFetchTime([
              deadlockApi.lastRefreshedAt(
                deadlockApi.assetsBaseUrl,
                '/v1/assets/heroes',
                {'only_active': 'true'},
              ),
              deadlockApi.lastRefreshedAt(
                deadlockApi.apiBaseUrl,
                '/v1/analytics/hero-stats',
              ),
              deadlockApi.lastRefreshedAt(
                deadlockApi.apiBaseUrl,
                '/v1/analytics/hero-ban-stats',
              ),
            ])?.toUtc().toIso8601String(),
          };
          break;

        case String p when RegExp(r'^/hero/\d+$').hasMatch(p):
          final heroId = int.parse(p.substring('/hero/'.length));
          result = await deadlockApi.getHeroById(heroId);
          break;

        case '/curated-builds':
          result = curatedBuilds.publicDocument();
          break;

        case String p when RegExp(r'^/curated-builds/\d+$').hasMatch(p):
          result = curatedBuilds.findByHeroId(
            int.parse(p.split('/').last),
          );
          if (result == null) {
            throw const ApiException(
                HttpStatus.notFound, 'Curated build not found');
          }
          try {
            result = await deadlockApi.enrichCuratedBuild(result);
          } catch (_) {
            result['dataSource'] = 'curated';
            result['itemMetadataUnavailable'] = true;
          }
          break;

        case '/admin/curated-builds':
          _requireAdmin(currentUser);
          if (request.method == 'POST') {
            result = await curatedBuilds.replaceDocument(
              parsedBody['document'],
              actorId: currentUser!.id,
            );
          } else {
            result = curatedBuilds.getDocument();
          }
          break;

        case '/build/all':
          result = await deadlockApi.getBuilds(
            heroId: query.containsKey('heroId')
                ? _positiveInt(query['heroId'], 'heroId')
                : null,
            limit: queryLimit(query),
            sortBy: querySort(
              query,
              const {'recent', 'popularity', 'winRate'},
            ),
            searchQuery: querySearch(query, 'searchQuery'),
            featuredOnly: queryBoolean(query, 'featuredOnly'),
          );
          break;

        case '/build/featured':
          result = await deadlockApi.getBuilds(
            limit: queryLimit(query, fallback: 10),
            featuredOnly: true,
          );
          break;

        case String p when RegExp(r'^/build/\d+$').hasMatch(p):
          result = await deadlockApi
              .getBuildById(int.tryParse(p.split('/').last) ?? 0);
          break;

        case '/player/search':
          result = await deadlockApi.searchPlayers(
            querySearch(query) ?? '',
          );
          break;

        case '/player/stats':
          result = await deadlockApi.getPlayerStats(
            _positiveInt(query['accountId'], 'accountId'),
          );
          break;

        case '/player/matches':
          result = await deadlockApi.getPlayerMatches(
            _positiveInt(query['accountId'], 'accountId'),
            limit: queryLimit(query),
          );
          break;

        case '/stats/leaderboard':
          final region = query['region'];
          const regions = {
            'Global',
            'EU',
            'NA',
            'Asia',
            'Europe',
            'SA',
            'Oceania'
          };
          if (region != null && !regions.contains(region)) {
            throw const ApiException(HttpStatus.badRequest, 'Invalid region');
          }
          result = await deadlockApi.getLeaderboard(
            region: region,
            limit: queryLimit(query, fallback: 100),
          );
          break;

        case '/item/all':
          result = await deadlockApi.getItems();
          break;

        case String p when RegExp(r'^/item/slot/[a-zA-Z]+$').hasMatch(p):
          result = await deadlockApi.getItemsBySlotType(p.split('/').last);
          break;

        case String p when RegExp(r'^/item/tier/[1-4]$').hasMatch(p):
          result = await deadlockApi
              .getItemsByTier(int.tryParse(p.split('/').last) ?? 0);
          break;

        case String p when RegExp(r'^/item/\d+$').hasMatch(p):
          result = await deadlockApi
              .getItemById(int.tryParse(p.split('/').last) ?? 0);
          break;

        case '/stats/global':
          result = await deadlockApi.getGlobalStats();
          break;

        case '/announcements':
          result = auth.getAnnouncements();
          break;

        case '/admin/announcements':
          _requireModerator(currentUser);
          result = auth.getAllAnnouncements();
          break;

        case '/admin/announcements/create':
          _requireModerator(currentUser);
          _requirePost(request);
          final message = '${parsedBody['message'] ?? ''}'.trim();
          if (message.isEmpty || message.length > 2000) {
            throw const ApiException(
              HttpStatus.badRequest,
              'Announcement message must contain 1-2000 characters',
            );
          }
          final type = '${parsedBody['type'] ?? 'info'}';
          if (!{'info', 'warning', 'error', 'success'}.contains(type)) {
            throw const ApiException(
              HttpStatus.badRequest,
              'Invalid announcement type',
            );
          }
          result = await auth.createAnnouncement(
            message,
            type,
            currentUser!.username,
          );
          break;

        case '/admin/announcements/update':
          _requireModerator(currentUser);
          _requirePost(request);
          final message = parsedBody['message'] == null
              ? null
              : '${parsedBody['message']}'.trim();
          if (message != null && (message.isEmpty || message.length > 2000)) {
            throw const ApiException(
              HttpStatus.badRequest,
              'Announcement message must contain 1-2000 characters',
            );
          }
          final type = parsedBody['type']?.toString();
          if (type != null &&
              !{'info', 'warning', 'error', 'success'}.contains(type)) {
            throw const ApiException(
              HttpStatus.badRequest,
              'Invalid announcement type',
            );
          }
          final enabled = parsedBody['enabled'];
          if (enabled != null && enabled is! bool) {
            throw const ApiException(
              HttpStatus.badRequest,
              'enabled must be a boolean',
            );
          }
          result = await auth.updateAnnouncement(
            _positiveInt(parsedBody['id'], 'id'),
            message: message,
            type: type,
            enabled: enabled as bool?,
          );
          if (result == null) {
            throw const ApiException(
              HttpStatus.notFound,
              'Announcement not found',
            );
          }
          break;

        case '/admin/announcements/delete':
          _requireModerator(currentUser);
          _requirePost(request);
          await auth.deleteAnnouncement(_positiveInt(parsedBody['id'], 'id'));
          result = {'success': true};
          break;

        case String p when RegExp(r'^/user/profile/\d+$').hasMatch(p):
          final userId = int.parse(p.substring('/user/profile/'.length));
          result = auth.getPublicProfile(userId);
          if (result == null) {
            throw const ApiException(HttpStatus.notFound, 'User not found');
          }
          final profile = result as Map<String, dynamic>;
          if (profile['steamAccountId'] != null) {
            try {
              final steamData = await deadlockApi
                  .getPlayerStats(profile['steamAccountId'] as int);
              if (steamData != null) {
                profile['steamPlayerData'] = steamData;
              }
            } catch (_) {}
          }
          break;

        default:
          throw ApiException(HttpStatus.notFound, 'Route not found: $path');
      }

      if (result == null) {
        throw const ApiException(HttpStatus.notFound, 'Resource not found');
      }
      response.statusCode = result is Map && result['statusCode'] is int
          ? result.remove('statusCode') as int
          : HttpStatus.ok;
      if (result is Map && result['retryAfter'] is int) {
        response.headers.set('Retry-After', result['retryAfter']);
      }
      response.write(jsonEncode(result));
    } on http.ClientException {
      response.statusCode = HttpStatus.badGateway;
      response.write(jsonEncode({
        'error': 'Could not reach the Deadlock API. Please try again.',
      }));
    } on HttpException catch (error) {
      stderr.writeln('Upstream request failed: ${error.message}');
      response.statusCode = HttpStatus.badGateway;
      response.write(jsonEncode({
        'error':
            'Live Deadlock data is temporarily unavailable. Please try again.',
      }));
    } on TimeoutException {
      response.statusCode = HttpStatus.gatewayTimeout;
      response.write(jsonEncode({
        'error': 'The Deadlock API took too long to respond. Please try again.',
      }));
    } on FormatException {
      response.statusCode = HttpStatus.badGateway;
      response.write(jsonEncode({
        'error': 'The Deadlock API returned an unexpected response.',
      }));
    } on ApiException catch (error) {
      response.statusCode = error.statusCode;
      if (error.retryAfterSeconds case final retryAfter?) {
        response.headers.set('Retry-After', retryAfter);
      }
      response.write(jsonEncode(error.toJson()));
    } catch (error, stackTrace) {
      stderr.writeln('Request failed: $error\n$stackTrace');
      response.statusCode = HttpStatus.internalServerError;
      response.write(jsonEncode({'error': 'Internal server error'}));
    } finally {
      await response.close();
    }
  }

  String _clientAddress(HttpRequest request) {
    if (trustProxyHeaders) {
      final forwarded = request.headers.value('X-Forwarded-For');
      if (forwarded != null) {
        final address = forwarded.split(',').first.trim();
        if (InternetAddress.tryParse(address) != null) return address;
      }
    }
    return request.connectionInfo?.remoteAddress.address ?? 'unknown';
  }
}

Future<Map<String, dynamic>> _readBody(HttpRequest request) async {
  if (request.method == 'GET' || request.method == 'HEAD') {
    return <String, dynamic>{};
  }
  final maxBytes = request.uri.path == '/admin/curated-builds'
      ? _maxCuratedDocumentBytes
      : _maxBodyBytes;
  if (request.headers.contentLength > maxBytes) {
    request.response.statusCode = HttpStatus.requestEntityTooLarge;
    await request.drain<void>();
    throw const ApiException(
      HttpStatus.requestEntityTooLarge,
      'Request body is too large',
    );
  }
  final builder = BytesBuilder(copy: false);
  await for (final chunk in request.timeout(const Duration(seconds: 15))) {
    builder.add(chunk);
    if (builder.length > maxBytes) {
      request.response.statusCode = HttpStatus.requestEntityTooLarge;
      await request.drain<void>();
      throw const ApiException(
        HttpStatus.requestEntityTooLarge,
        'Request body is too large',
      );
    }
  }
  if (builder.isEmpty) return <String, dynamic>{};
  try {
    final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } on FormatException {
    // Reported consistently below for malformed JSON and non-object payloads.
  }
  throw const ApiException(
    HttpStatus.badRequest,
    'Request body must be a valid JSON object',
  );
}

void _requirePost(HttpRequest request) {
  if (request.method != 'POST') throw ApiException.postRequired();
}

void _requireUser(UserAccount? user) {
  if (user == null) throw ApiException.unauthenticated();
}

void _requireModerator(UserAccount? user) {
  _requireUser(user);
  if (user!.role != 'admin' && user.role != 'moderator') {
    throw ApiException.forbidden();
  }
}

void _requireAdmin(UserAccount? user) {
  _requireUser(user);
  if (user!.role != 'admin') throw ApiException.forbidden();
}

int _positiveInt(Object? value, String name) {
  final parsed = value is int ? value : int.tryParse('$value');
  if (parsed == null || parsed <= 0) {
    throw ApiException(
        HttpStatus.badRequest, '$name must be a positive integer');
  }
  return parsed;
}
