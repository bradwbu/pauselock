import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class PauselockClient {
  static late Uri _serverUri;
  static http.Client _client = http.Client();

  static void initialize(String serverUrl, {http.Client? client}) {
    _serverUri = Uri.parse(serverUrl.endsWith('/') ? serverUrl : '$serverUrl/');
    if (client != null) {
      _client.close();
      _client = client;
    }
  }

  static Future<Map<String, dynamic>?> getPlayerStats(int accountId) async {
    final result = await _getJson('/player/stats', {'accountId': '$accountId'});
    return result as Map<String, dynamic>?;
  }

  static void resetForTesting() {
    _itemCache.clear();
    _client.close();
    _client = http.Client();
  }

  static Future<List<dynamic>?> searchPlayers(String query) async {
    final result = await _getJson('/player/search', {'query': query});
    return result as List<dynamic>?;
  }

  static Future<HeroDataResponse> getAllHeroes({
    Map<String, dynamic>? filter,
    bool forceRefresh = false,
  }) async {
    if (forceRefresh) {
      final result = await _postJson('/hero/refresh', const {});
      return _parseHeroResponse(result);
    }
    final result = await _getJson('/hero/all', _stringParams(filter));
    return _parseHeroResponse(result);
  }

  static Future<Map<String, dynamic>?> getHeroById(int heroId) async {
    final result = await _getJson('/hero/$heroId');
    return result as Map<String, dynamic>?;
  }

  static Future<Map<String, dynamic>> getCuratedBuilds() async {
    final result = await _getJson('/curated-builds');
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<Map<String, dynamic>?> getCuratedBuildByHero(int heroId) async {
    final result = await _getJson('/curated-builds/$heroId');
    if (result == null) return null;
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<List<dynamic>?> getBuilds(
      {Map<String, dynamic>? filter}) async {
    final result = await _getJson('/build/all', _stringParams(filter));
    return result as List<dynamic>?;
  }

  static Future<List<dynamic>?> getBuildsByHero(int heroId) async {
    final result =
        await _getJson('/build/all', {'heroId': '$heroId', 'limit': '10'});
    return result as List<dynamic>?;
  }

  static final Map<int, Map<String, dynamic>> _itemCache = {};

  static Future<Map<int, Map<String, dynamic>>> getAllItems() async {
    if (_itemCache.isNotEmpty) return _itemCache;
    try {
      final result = await _getJson('/item/all');
      if (result is List) {
        for (final item in result) {
          if (item is Map && item['id'] != null) {
            final intId = item['id'] is int
                ? item['id']
                : int.tryParse('${item['id']}') ?? 0;
            _itemCache[intId] = Map<String, dynamic>.from(item);
          }
        }
        if (_itemCache.isNotEmpty) return _itemCache;
      }
    } catch (_) {
      // Try the direct live assets API below.
    }
    if (_itemCache.isNotEmpty) return _itemCache;
    try {
      final response = await _client
          .get(Uri.parse('https://api.deadlock-api.com/v1/assets/items'))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        for (final item in data) {
          if (item is Map && item['id'] != null) {
            final intId = item['id'] is int
                ? item['id']
                : int.tryParse('${item['id']}') ?? 0;
            _itemCache[intId] = Map<String, dynamic>.from(item);
          }
        }
      }
    } catch (_) {}
    return _itemCache;
  }

  static Future<List<Map<String, dynamic>>?> getItemsBySlotType(
      String slotType) async {
    final result = await _getJson('/item/slot/$slotType');
    if (result is List) return result.cast<Map<String, dynamic>>();
    return null;
  }

  static Future<Map<String, dynamic>?> getItemById(int itemId) async {
    final itemsCache = await getAllItems();
    return itemsCache[itemId];
  }

  static Future<Map<String, dynamic>?> getBuildById(int buildId) async {
    final result = await _getJson('/build/$buildId');
    if (result == null) return null;

    final map = Map<String, dynamic>.from(result as Map);
    final itemsCache = await getAllItems();

    if (map['itemDetails'] is List) {
      map['itemIds'] = (map['itemDetails'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } else if (map['itemIds'] != null) {
      final List itemIds = map['itemIds'];
      map['itemIds'] = itemIds.map((id) {
        final intId = int.tryParse('$id') ?? 0;
        final itemDetails = itemsCache[intId];
        return <String, dynamic>{
          'id': intId,
          'name': itemDetails?['name']?.toString() ?? 'Unavailable item $id',
          'imageUrl': itemDetails?['imageUrl']?.toString() ?? '',
          'cost': itemDetails?['cost'] ?? 0,
          'slotType': itemDetails?['slotType']?.toString() ?? '',
          'tier': itemDetails?['tier'] ?? 0,
        };
      }).toList();
    }

    final heroes = await getAllHeroes();
    final heroId = map['heroId'];
    final hero =
        heroes.heroes.where((hero) => hero['id'] == heroId).firstOrNull;
    map['refreshedAt'] = heroes.refreshedAt?.toIso8601String();
    if (hero != null && hero is Map) {
      map['heroIconUrl'] = hero['iconUrl'] ?? hero['bannerPortraitUrl'];
    }

    return map;
  }

  static Future<List<dynamic>?> getFeaturedBuilds({int limit = 10}) async {
    final result = await _getJson('/build/featured', {'limit': '$limit'});
    return result as List<dynamic>?;
  }

  static Future<List<dynamic>?> getLeaderboard(
      {String? region, int limit = 100}) async {
    final result = await _getJson('/stats/leaderboard', {
      if (region != null) 'region': region,
      'limit': '$limit',
    });
    return result as List<dynamic>?;
  }

  static Future<List<dynamic>?> getPlayerMatches(int accountId,
      {int limit = 20}) async {
    final result = await _getJson('/player/matches', {
      'accountId': '$accountId',
      'limit': '$limit',
    });
    return result as List<dynamic>?;
  }

  static Future<Map<String, dynamic>?> getGlobalStats() async {
    final result = await _getJson('/stats/global');
    return result as Map<String, dynamic>?;
  }

  static Future<dynamic> _getJson(String path,
      [Map<String, String>? query]) async {
    try {
      final cleanPath = path.startsWith('/') ? path.substring(1) : path;
      var uri = _serverUri.resolve(cleanPath);
      if (query != null && query.isNotEmpty) {
        uri = uri.replace(queryParameters: query);
      }
      final response = await _client.get(
        uri,
        headers: {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const ApiException('The live data request failed.');
      }
      return jsonDecode(response.body);
    } catch (_) {
      throw const ApiException(
          'Live Deadlock data is temporarily unavailable.');
    }
  }

  static HeroDataResponse _parseHeroResponse(dynamic result) {
    if (result is Map && result['heroes'] is List) {
      return HeroDataResponse(
        heroes: result['heroes'] as List<dynamic>,
        refreshedAt: DateTime.tryParse('${result['refreshedAt']}'),
      );
    }
    throw const ApiException('Live hero data is unavailable.');
  }

  static Future<dynamic> _postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final cleanPath = path.startsWith('/') ? path.substring(1) : path;
      final response = await _client
          .post(
            _serverUri.resolve(cleanPath),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const ApiException('The live data refresh failed.');
      }
      return jsonDecode(response.body);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('Could not reach the live data service.');
    }
  }

  static Map<String, String> _stringParams(Map<String, dynamic>? values) {
    if (values == null) return {};
    return values.map((key, value) => MapEntry(key, '$value'));
  }
}

class HeroDataResponse {
  const HeroDataResponse({required this.heroes, this.refreshedAt});

  final List<dynamic> heroes;
  final DateTime? refreshedAt;
}

class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
