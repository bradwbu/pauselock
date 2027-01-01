import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:pauselock_server/src/generated/protocol.dart';
import 'package:pauselock_server/src/services/hero_tier_calculator.dart';

/// Fetches and normalizes data exclusively from the Deadlock APIs.
///
/// Cached API responses retain their actual fetch time. A refresh request
/// bypasses those caches, and upstream failures propagate to the HTTP layer.
class DeadlockApiService {
  DeadlockApiService({
    http.Client? client,
    Uri? apiBaseUrl,
    Uri? assetsBaseUrl,
    DateTime Function()? now,
  })  : _client = client ?? http.Client(),
        apiBaseUrl = apiBaseUrl ??
            Uri.parse(
              Platform.environment['DEADLOCK_API_URL'] ??
                  'https://api.deadlock-api.com',
            ),
        assetsBaseUrl = assetsBaseUrl ??
            Uri.parse(
              Platform.environment['DEADLOCK_ASSETS_API_URL'] ??
                  'https://api.deadlock-api.com',
            ),
        _now = now ?? DateTime.now;

  final http.Client _client;
  final Uri apiBaseUrl;
  final Uri assetsBaseUrl;
  final DateTime Function() _now;
  final Map<String, _CacheEntry> _cache = {};

  DateTime? lastRefreshedAt(Uri baseUrl, String path,
      [Map<String, String>? query]) {
    final uri = baseUrl.replace(
      path: path,
      queryParameters: query?.isEmpty ?? true ? null : query,
    );
    return _cache[uri.toString()]?.fetchedAt;
  }

  static const itemUrl = 'https://api.deadlock-api.com/v1/assets/items';

  Future<Map<String, dynamic>> health() async {
    final data = await _getMap(apiBaseUrl, '/v1/info/health');
    return {'status': 'ok', 'upstream': data};
  }

  Future<List<Map<String, dynamic>>> getHeroes({
    int? limit,
    String? sortBy,
    List<String>? roles,
    String? searchQuery,
    bool forceRefresh = false,
  }) async {
    final responses = await Future.wait([
      _getList(
        assetsBaseUrl,
        '/v1/assets/heroes',
        {'only_active': 'true'},
        forceRefresh,
      ),
      _getList(
        apiBaseUrl,
        '/v1/analytics/hero-stats',
        null,
        forceRefresh,
      ),
      _getList(
        apiBaseUrl,
        '/v1/analytics/hero-ban-stats',
        null,
        forceRefresh,
      ),
    ]);
    final heroes = responses[0];
    final heroStats = responses[1];
    final statsByHero = _aggregateHeroStats(heroStats);
    final bansByHero = _aggregateHeroStats(responses[2]);
    final totalMatches = statsByHero.values.fold<int>(
      0,
      (total, stat) => total + _asInt(stat['matches']),
    );
    final totalBans = bansByHero.values.fold<int>(
      0,
      (total, stat) => total + _asInt(stat['bans']),
    );
    final maxMatches = statsByHero.values.fold<int>(1, (max, stat) {
      final matches = _asInt(stat['matches']);
      return matches > max ? matches : max;
    });

    var mapped = heroes
        .where((hero) => hero['player_selectable'] != false)
        .map((hero) => _mapHero(
              hero,
              statsByHero[_asInt(hero['id'])],
              bansByHero[_asInt(hero['id'])],
              totalMatches: totalMatches,
              totalBans: totalBans,
              maxMatches: maxMatches,
            ))
        .toList();

    if (roles?.isNotEmpty ?? false) {
      final roleSet = roles!.map((role) => role.toLowerCase()).toSet();
      mapped = mapped.where((hero) {
        final heroRoles = (hero['roles'] as List)
            .map((role) => '$role'.toLowerCase())
            .toSet();
        return heroRoles.intersection(roleSet).isNotEmpty;
      }).toList();
    }

    if (searchQuery?.isNotEmpty ?? false) {
      final query = searchQuery!.toLowerCase();
      mapped = mapped
          .where((hero) =>
              '${hero['name']}'.toLowerCase().contains(query) ||
              '${hero['fullName']}'.toLowerCase().contains(query))
          .toList();
    }

    switch (sortBy) {
      case 'winRate':
        mapped.sort((a, b) =>
            _asDouble(b['winRate']).compareTo(_asDouble(a['winRate'])));
      case 'pickRate':
      case 'popularity':
        mapped.sort((a, b) =>
            _asInt(b['matchesPlayed']).compareTo(_asInt(a['matchesPlayed'])));
      case 'banRate':
        mapped.sort((a, b) =>
            _asDouble(b['banRate']).compareTo(_asDouble(a['banRate'])));
      default:
        mapped.sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    }
    final result = limit == null ? mapped : mapped.take(limit).toList();
    return result.map((hero) => {...hero, 'dataSource': 'live'}).toList();
  }

  Future<Map<String, dynamic>?> getHeroById(int heroId,
      {bool forceRefresh = false}) async {
    final heroes = await getHeroes(forceRefresh: forceRefresh);
    return heroes.where((hero) => hero['id'] == heroId).firstOrNull;
  }

  Future<List<Map<String, dynamic>>> getBuilds({
    int? heroId,
    int limit = 20,
    String? sortBy,
    String? searchQuery,
    bool featuredOnly = false,
    bool forceRefresh = false,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'only_latest': 'true',
      'sort_direction': 'desc',
      if (heroId != null) 'hero_id': '$heroId',
      if (searchQuery?.isNotEmpty ?? false) 'search_name': searchQuery!,
      'sort_by': switch (sortBy) {
        'recent' => 'updated_at',
        'popularity' => 'favorites',
        _ => featuredOnly ? 'weekly_favorites' : 'favorites',
      },
    };
    final responses = await Future.wait([
      _getList(apiBaseUrl, '/v1/builds', query, forceRefresh),
      getHeroes(forceRefresh: forceRefresh),
    ]);
    final heroNames = {
      for (final hero in responses[1]) _asInt(hero['id']): '${hero['name']}',
    };
    var builds = responses[0]
        .map((build) => _mapBuild(build, heroNames))
        .where((build) => build['id'] != null)
        .toList();
    builds = await enrichBuildItems(builds, forceRefresh: forceRefresh);
    return builds.map((build) => {...build, 'dataSource': 'live'}).toList();
  }

  Future<Map<String, dynamic>?> getBuildById(int buildId,
      {bool forceRefresh = false}) async {
    final responses = await Future.wait([
      _getList(
        apiBaseUrl,
        '/v1/builds',
        {'build_id': '$buildId', 'limit': '1'},
        forceRefresh,
      ),
      getHeroes(forceRefresh: forceRefresh),
    ]);
    final heroNames = {
      for (final hero in responses[1]) _asInt(hero['id']): '${hero['name']}',
    };
    final build =
        responses[0].map((value) => _mapBuild(value, heroNames)).firstOrNull;
    if (build == null) return null;
    final enriched =
        await enrichBuildItems([build], forceRefresh: forceRefresh);
    return {
      ...(enriched.isEmpty ? build : enriched.first),
      'dataSource': 'live'
    };
  }

  Future<List<Map<String, dynamic>>> searchPlayers(String query) async {
    if (query.trim().isEmpty) return [];
    final players = await _getList(
      apiBaseUrl,
      '/v1/players/steam-search',
      {'search_query': query},
    );
    return players
        .map((player) => {..._mapSteamPlayer(player), 'dataSource': 'live'})
        .toList();
  }

  Future<Map<String, dynamic>?> getPlayerStats(int accountId) async {
    final responses = await Future.wait([
      _getList(
        apiBaseUrl,
        '/v1/players/steam',
        {'account_ids': '$accountId'},
      ),
      _getList(apiBaseUrl, '/v1/players/$accountId/match-history', {
        'only_stored_history': 'true',
      }),
      _getList(apiBaseUrl, '/v1/players/$accountId/mmr-history'),
      getHeroes(),
    ]);
    final profile = responses[0].firstOrNull ?? {};
    final matches = responses[1];
    final mmr = responses[2];
    final heroNames = {
      for (final hero in responses[3]) _asInt(hero['id']): '${hero['name']}',
    };
    return {
      ..._mapPlayerStats(accountId, profile, matches, mmr, heroNames),
      'dataSource': 'live',
    };
  }

  Future<List<Map<String, dynamic>>> getPlayerMatches(int accountId,
      {int limit = 20}) async {
    final matches =
        await _getList(apiBaseUrl, '/v1/players/$accountId/match-history', {
      'only_stored_history': 'true',
    });
    return matches.take(limit).toList();
  }

  Future<Map<String, dynamic>?> getPlayerRank(int accountId) async {
    final history =
        await _getList(apiBaseUrl, '/v1/players/$accountId/mmr-history');
    return history.isEmpty ? null : history.last;
  }

  Future<List<Map<String, dynamic>>> getLeaderboard({
    String? region,
    int limit = 100,
    bool forceRefresh = false,
  }) async {
    final apiRegion = _mapRegion(region);
    final response = await _getMap(
      apiBaseUrl,
      '/v1/leaderboard/$apiRegion',
      null,
      forceRefresh,
    );
    final entries = (response['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((entry) => _mapLeaderboardEntry(entry, apiRegion))
        .take(limit)
        .toList();
    final accountIds = entries
        .map((entry) => entry['accountId'] as int)
        .where((id) => id > 0)
        .toSet()
        .toList();
    if (accountIds.isNotEmpty) {
      final profiles = await _getList(
        apiBaseUrl,
        '/v1/players/steam',
        {'account_ids': accountIds.join(',')},
        forceRefresh,
      );
      final avatars = <int, String>{};
      for (final profile in profiles) {
        final id = _asInt(profile['account_id']);
        final avatar = profile['avatarfull'] ?? profile['avatarmedium'] ?? '';
        if (id > 0 && avatar.toString().isNotEmpty) avatars[id] = '$avatar';
      }
      for (final entry in entries) {
        final id = entry['accountId'] as int;
        if (avatars.containsKey(id)) entry['avatarUrl'] = avatars[id];
      }
    }
    return entries.map((entry) => {...entry, 'dataSource': 'live'}).toList();
  }

  Future<List<ItemData>> getItems({bool forceRefresh = false}) async {
    final items = await _fetchItems(forceRefresh: forceRefresh);
    return items.where(_isPurchasable).map(_toItemData).toList();
  }

  Future<List<ItemData>> getItemsBySlotType(String slotType) async {
    final items = await _fetchItems();
    return items
        .where((item) =>
            _isPurchasable(item) && '${item['item_slot_type']}' == slotType)
        .map(_toItemData)
        .toList();
  }

  Future<List<ItemData>> getItemsByTier(int tier) async {
    final items = await _fetchItems();
    return items
        .where(
            (item) => _isPurchasable(item) && '${item['item_tier']}' == '$tier')
        .map(_toItemData)
        .toList();
  }

  Future<ItemData?> getItemById(int itemId) async {
    final items = await _fetchItems();
    final match = items.cast<Map<String, dynamic>?>().firstWhere(
        (item) => _asInt(item?['id']) == itemId,
        orElse: () => null);
    return match == null ? null : _toItemData(match);
  }

  Future<Map<String, dynamic>> getGlobalStats() async {
    final heroes = await _getList(apiBaseUrl, '/v1/analytics/hero-stats');
    final totals = heroes.fold(
      {'matches': 0, 'players': 0, 'wins': 0, 'losses': 0},
      (Map<String, int> total, hero) => {
        'matches': total['matches']! + _asInt(hero['matches']),
        'players': total['players']! + _asInt(hero['players']),
        'wins': total['wins']! + _asInt(hero['wins']),
        'losses': total['losses']! + _asInt(hero['losses']),
      },
    );
    final completed = totals['wins']! + totals['losses']!;
    return {
      'activePlayers': totals['players'],
      'analyzedMatches': totals['matches'],
      'averageWinRate':
          completed == 0 ? null : _round(totals['wins']! * 100 / completed),
      'dataSource': 'live',
    };
  }

  Future<Map<String, dynamic>?> getHeroWinRates({int? heroId}) async {
    final heroes = await getHeroes();
    if (heroId == null) return {'heroes': heroes};
    return heroes.where((hero) => hero['id'] == heroId).firstOrNull;
  }

  Future<Map<String, dynamic>?> getMetaBuilds(
      {int? heroId, int limit = 20}) async {
    final builds =
        await getBuilds(heroId: heroId, limit: limit, featuredOnly: true);
    return {'builds': builds};
  }

  Future<Map<String, dynamic>?> getWinRates({String? timeframe}) =>
      getGlobalStats();

  Future<List<Map<String, dynamic>>> enrichBuildItems(
    List<Map<String, dynamic>> builds, {
    bool forceRefresh = false,
  }) async {
    final items = await _fetchItems(forceRefresh: forceRefresh);
    final itemsById = {
      for (final item in items) _asInt(item['id']): item,
    };
    return builds.map((build) => _enrichBuildItems(build, itemsById)).toList();
  }

  Map<String, dynamic> _enrichBuildItems(
    Map<String, dynamic> build,
    Map<int, Map<String, dynamic>> itemsById,
  ) {
    final rawIds = (build['itemIds'] as List?) ?? [];
    final names = <String>[];
    final details = <Map<String, dynamic>>[];
    for (final rawId in rawIds) {
      final id = int.tryParse('$rawId') ?? _asInt(rawId);
      final item = itemsById[id];
      if (item == null) {
        // A published build can reference a retired or removed item. Preserve
        // its real ID instead of rejecting the entire live build response.
        details.add({
          'id': id,
          'name': 'Unavailable item $id',
          'imageUrl': '',
          'slotType': '',
          'cost': 0,
          'tier': 0,
        });
        continue;
      }
      names.add(_toItemData(item).name);
      details.add({
        'id': id,
        'name': _toItemData(item).name,
        'imageUrl': '${item['image_webp'] ?? item['image'] ?? ''}',
        'slotType': '${item['item_slot_type'] ?? ''}',
        'cost': _asInt(item['cost']),
        'tier': _asInt(item['item_tier']),
      });
    }
    return {...build, 'items': names, 'itemDetails': details};
  }

  Future<List<Map<String, dynamic>>> _fetchItems({
    bool forceRefresh = false,
  }) async {
    final data = await _get(
      Uri.parse(itemUrl),
      '',
      null,
      forceRefresh,
    );
    return (data as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Map<int, Map<String, dynamic>> _aggregateHeroStats(
    List<Map<String, dynamic>> rows,
  ) {
    final result = <int, Map<String, dynamic>>{};
    for (final row in rows) {
      final id = _asInt(row['hero_id']);
      if (id <= 0) continue;
      final current = result.putIfAbsent(id, () => <String, dynamic>{});
      for (final field in ['wins', 'losses', 'matches', 'players', 'bans']) {
        current[field] = _asInt(current[field]) + _asInt(row[field]);
      }
    }
    return result;
  }

  Future<dynamic> _get(
    Uri baseUrl,
    String path, [
    Map<String, String>? query,
    bool forceRefresh = false,
  ]) async {
    final requestUri = path.isEmpty
        ? baseUrl.replace(
            queryParameters: query?.isEmpty ?? true ? null : query,
          )
        : baseUrl.replace(
            path: path,
            queryParameters: query?.isEmpty ?? true ? null : query,
          );
    final key = requestUri.toString();
    final cached = _cache[key];
    if (!forceRefresh && cached != null && !cached.isExpired(_now())) {
      return cached.data;
    }
    http.Response? response;
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        response = await _client.get(requestUri, headers: {
          'Accept': 'application/json',
          if (forceRefresh) 'Cache-Control': 'no-cache',
        }).timeout(const Duration(seconds: 15));
        final contentType = response.headers.entries
                .where((entry) => entry.key.toLowerCase() == 'content-type')
                .map((entry) => entry.value)
                .firstOrNull ??
            '';
        if (response.headers.isNotEmpty &&
            !contentType.toLowerCase().contains('application/json')) {
          throw HttpException(
            'Upstream returned ${contentType.isEmpty ? 'non-JSON content' : contentType} instead of JSON',
            uri: requestUri,
          );
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException(
            'GET $requestUri failed with ${response.statusCode}',
            uri: requestUri,
          );
        }
        final data = jsonDecode(response.body);
        _cache[key] = _CacheEntry(data, _now());
        return data;
      } on FormatException catch (error) {
        lastError = error;
      } on http.ClientException catch (error) {
        lastError = error;
      } on TimeoutException catch (error) {
        lastError = error;
      } on HttpException catch (error) {
        lastError = error;
      }
    }
    throw lastError ??
        HttpException('Upstream request failed', uri: requestUri);
  }

  Future<List<Map<String, dynamic>>> _getList(
    Uri baseUrl,
    String path, [
    Map<String, String>? query,
    bool forceRefresh = false,
  ]) async {
    final data = await _get(baseUrl, path, query, forceRefresh);
    return (data as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> _getMap(
    Uri baseUrl,
    String path, [
    Map<String, String>? query,
    bool forceRefresh = false,
  ]) async {
    final data = await _get(baseUrl, path, query, forceRefresh);
    return Map<String, dynamic>.from(data as Map);
  }

  /// Resolve editorial item IDs to current upstream metadata. Curated JSON
  /// remains available when the upstream item catalog is unavailable.
  Future<Map<String, dynamic>> enrichCuratedBuild(
      Map<String, dynamic> build) async {
    final items = await _fetchItems();
    final byId = {for (final item in items) _asInt(item['id']): item};
    final result = _copyMap(build);
    final phases = result['phases'] as Map<String, dynamic>;
    for (final phase in phases.values) {
      final groups = phase as Map<String, dynamic>;
      for (final group in groups.values) {
        final entries = (group as List).cast<Map<String, dynamic>>();
        for (final entry in entries) {
          final item = byId[_asInt(entry['itemId'])];
          entry['name'] = item == null
              ? 'Unavailable item ${entry['itemId']}'
              : _toItemData(item).name;
          entry['imageUrl'] = '${item?['image_webp'] ?? item?['image'] ?? ''}';
          entry['slotType'] = '${item?['item_slot_type'] ?? ''}';
          entry['cost'] = _asInt(item?['cost']);
          entry['tier'] = _asInt(item?['item_tier']);
        }
      }
    }
    result['dataSource'] = 'curated';
    return result;
  }

  Map<String, dynamic> _copyMap(Map<String, dynamic> input) =>
      jsonDecode(jsonEncode(input)) as Map<String, dynamic>;

  Map<String, dynamic> _mapHero(
    Map<String, dynamic> hero,
    Map<String, dynamic>? stats,
    Map<String, dynamic>? bans, {
    required int totalMatches,
    required int totalBans,
    required int maxMatches,
  }) {
    final id = _asInt(hero['id']);
    final matches = _asInt(stats?['matches']);
    final wins = _asInt(stats?['wins']);
    final losses = _asInt(stats?['losses']);
    final completed = wins + losses;
    final name = '${hero['name'] ?? 'Unknown'}';
    final description =
        (hero['description'] as Map?)?.cast<String, dynamic>() ?? const {};
    final images =
        (hero['images'] as Map?)?.cast<String, dynamic>() ?? const {};
    final startingStats =
        (hero['starting_stats'] as Map?)?.cast<String, dynamic>() ?? const {};
    final heroType = '${hero['hero_type'] ?? ''}';
    final observedWinRate = HeroTierCalculator.observedWinRate(wins, losses);
    return {
      'id': id,
      'name': name,
      'fullName': name,
      'description': description['playstyle'] ??
          description['role'] ??
          description['lore'] ??
          '',
      'lore': description['lore'] ?? '',
      'playstyle': description['playstyle'] ?? '',
      'roleDescription': description['role'] ?? '',
      'iconUrl':
          images['icon_image_small_webp'] ?? images['icon_image_small'] ?? '',
      'bannerPortraitUrl':
          images['icon_hero_card_webp'] ?? images['icon_hero_card'] ?? '',
      'backgroundUrl':
          images['background_image_webp'] ?? images['background_image'] ?? '',
      'verticalUrl': images['top_bar_vertical_image_webp'] ??
          images['top_bar_vertical_image'] ??
          '',
      'roles': _heroRoles(hero),
      'primaryAttribute': heroType,
      'heroType': heroType,
      'complexity': _asInt(hero['complexity']),
      'tags': (hero['tags'] as List? ?? const []).map((tag) => '$tag').toList(),
      'baseHealth': _statValue(startingStats['max_health']).round(),
      'baseMana': _statValue(startingStats['stamina']).round(),
      'baseDamageMin': _statValue(startingStats['light_melee_damage']).round(),
      'baseDamageMax': _statValue(startingStats['heavy_melee_damage']).round(),
      'baseBulletDamage': _statValue(startingStats['bullet_damage']).round(),
      'baseArmor': _statValue(startingStats['bullet_armor_damage_reduction']),
      'baseMoveSpeed': _round(_statValue(startingStats['max_move_speed'])),
      'sprintSpeed': _round(_statValue(startingStats['sprint_speed'])),
      'baseHealthRegen': _round(_statValue(startingStats['base_health_regen'])),
      'bulletArmorReduction':
          _statValue(startingStats['bullet_armor_damage_reduction']),
      'techArmorReduction':
          _statValue(startingStats['tech_armor_damage_reduction']),
      'wins': wins,
      'losses': losses,
      'winRate': observedWinRate == null ? null : _round(observedWinRate),
      'pickRate':
          totalMatches == 0 ? null : _round(matches * 100 / totalMatches),
      'banRate': totalBans == 0
          ? null
          : _round(_asInt(bans?['bans']) * 100 / totalBans),
      'matchesPlayed': matches,
      'popularity': (matches * 100 / maxMatches).round(),
      'tier': HeroTierCalculator.classify(wins, losses),
      'tierScore': completed == 0
          ? null
          : _round(HeroTierCalculator.scoreFor(wins, losses)),
      'tierMethod': 'smoothed-win-rate-v1',
      'tierSampleMatches': completed,
      'abilities': _heroAbilities(hero),
    };
  }

  Map<String, dynamic> _mapBuild(
    Map<String, dynamic> wrapper,
    Map<int, String> heroNames,
  ) {
    final build =
        (wrapper['hero_build'] as Map?)?.cast<String, dynamic>() ?? wrapper;
    final heroId = _asInt(build['hero_id'] ?? wrapper['hero_id']);
    final favorites = _asInt(wrapper['num_favorites']);
    final weeklyFavorites = _asInt(wrapper['num_weekly_favorites']);
    return {
      'id': _asInt(build['hero_build_id']),
      'heroId': heroId,
      'heroName': heroNames[heroId] ?? 'Hero $heroId',
      'buildName': build['name'] ?? 'Untitled Build',
      'author': 'Steam ${build['author_account_id'] ?? 'Unknown'}',
      'authorAccountId': _asInt(build['author_account_id']),
      'itemIds': _extractBuildAbilityIds(build).map((id) => '$id').toList(),
      'items': _extractBuildAbilityIds(build).map((id) => 'Item $id').toList(),
      'talents': const <String>[],
      'description': build['description'] ?? '',
      'upvotes': favorites,
      'downvotes':
          _asInt(wrapper['num_ignores']) + _asInt(wrapper['num_reports']),
      'winRate': null,
      'matchesPlayed': null,
      'favorites': favorites,
      'weeklyFavorites': weeklyFavorites,
      'createdAt': _timestampToIso(_asInt(
          build['publish_timestamp'] ?? build['last_updated_timestamp'])),
      'isPublic': true,
      'isFeatured': weeklyFavorites > 0 || favorites > 0,
      'tags':
          (build['tags'] as List? ?? const []).map((tag) => '$tag').toList(),
    };
  }

  Map<String, dynamic> _mapSteamPlayer(Map<String, dynamic> player) => {
        'accountId': _asInt(player['account_id']),
        'playerName': player['personaname'] ?? 'Unknown',
        'avatarUrl':
            player['avatarfull'] ?? player['avatarmedium'] ?? player['avatar'],
        'profileUrl': player['profileurl'],
        'countryCode': player['countrycode'],
        'lastUpdated': player['last_updated'],
      };

  Map<String, dynamic> _mapPlayerStats(
    int accountId,
    Map<String, dynamic> profile,
    List<Map<String, dynamic>> matches,
    List<Map<String, dynamic>> mmrHistory,
    Map<int, String> heroNames,
  ) {
    final wins = matches
        .where((match) =>
            _asInt(match['match_result']) == _asInt(match['player_team']))
        .length;
    final losses = matches.length - wins;
    final kills = matches.fold<int>(
        0, (total, match) => total + _asInt(match['player_kills']));
    final deaths = matches.fold<int>(
        0, (total, match) => total + _asInt(match['player_deaths']));
    final assists = matches.fold<int>(
        0, (total, match) => total + _asInt(match['player_assists']));
    final heroCounts = <int, int>{};
    for (final match in matches) {
      final heroId = _asInt(match['hero_id']);
      heroCounts[heroId] = (heroCounts[heroId] ?? 0) + 1;
    }
    final sortedHeroes = heroCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final favoriteHeroId = sortedHeroes.isNotEmpty ? sortedHeroes.first.key : 0;
    final latestMmr =
        mmrHistory.isEmpty ? const <String, dynamic>{} : mmrHistory.last;
    final lastPlayedUnix =
        matches.isEmpty ? 0 : _asInt(matches.first['start_time']);
    return {
      'id': accountId,
      'accountId': accountId,
      'playerName': profile['personaname'] ?? 'Player $accountId',
      'avatarUrl':
          profile['avatarfull'] ?? profile['avatarmedium'] ?? profile['avatar'],
      'mmr': _asDouble(latestMmr['player_score']).round(),
      'rank': _asInt(latestMmr['rank']),
      'wins': wins,
      'losses': losses,
      'winRate': matches.isEmpty ? null : _round(wins * 100 / matches.length),
      'totalMatches': matches.length,
      'kills': kills,
      'deaths': deaths,
      'assists': assists,
      'kda': deaths == 0 ? kills + assists : _round((kills + assists) / deaths),
      'favoriteHero': heroNames[favoriteHeroId] ?? 'Unknown',
      'favoriteHeroId': favoriteHeroId,
      'topHeroes': sortedHeroes
          .take(3)
          .map((entry) => {
                'heroId': entry.key,
                'heroName': heroNames[entry.key] ?? 'Unknown',
                'matches': entry.value,
              })
          .toList(),
      'hoursPlayed': (matches.fold<int>(0,
                  (total, match) => total + _asInt(match['match_duration_s'])) /
              3600)
          .round(),
      'lastPlayed': lastPlayedUnix == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastPlayedUnix * 1000)
              .toIso8601String(),
    };
  }

  Map<String, dynamic> _mapLeaderboardEntry(Map entry, String region) {
    final accountIds = entry['possible_account_ids'] as List? ?? const [];
    final topHeroes = entry['top_hero_ids'] as List? ?? const [];
    return {
      'rank': _asInt(entry['rank']),
      'accountId': accountIds.isEmpty ? 0 : _asInt(accountIds.first),
      'playerName': entry['account_name'] ?? 'Unknown',
      'mmr': _asInt(entry['badge_level']),
      'region': region,
      'heroId': topHeroes.isEmpty ? 0 : _asInt(topHeroes.first),
      'heroName': topHeroes.isEmpty ? 'Unknown' : 'Hero ${topHeroes.first}',
    };
  }

  List<String> _heroRoles(Map<String, dynamic> hero) {
    final heroType = '${hero['hero_type'] ?? ''}'.toLowerCase();
    final roles = <String>{
      switch (heroType) {
        'marksman' => 'Carry',
        'brawler' => 'Brawler',
        'assassin' => 'Assassin',
        'mystic' => 'Mystic',
        'tank' => 'Tank',
        'support' => 'Support',
        _ => 'Carry',
      },
    };
    for (final tag in hero['tags'] as List? ?? const []) {
      final lower = '$tag'.toLowerCase();
      if (lower.contains('support')) roles.add('Support');
      if (lower.contains('tank') || lower.contains('bruiser')) {
        roles.add('Tank');
      }
      if (lower.contains('explosive') || lower.contains('magic')) {
        roles.add('Mage');
      }
    }
    return roles.toList();
  }

  List<Map<String, dynamic>> _heroAbilities(Map<String, dynamic> hero) {
    final items = (hero['items'] as Map?)?.cast<String, dynamic>() ?? const {};
    final abilities = <Map<String, dynamic>>[];
    for (final entry in items.entries) {
      if (!entry.key.startsWith('signature')) continue;
      final className = '${entry.value}';
      abilities.add({
        'key': entry.key,
        'className': className,
        'name': _cleanAbilityName(className),
      });
    }
    return abilities;
  }

  String _cleanAbilityName(String raw) {
    if (raw.isEmpty) return raw;
    var cleaned = raw;
    for (final prefix in ['ability_', 'citadel_ability_', 'citadel_weapon_']) {
      if (cleaned.startsWith(prefix)) {
        cleaned = cleaned.substring(prefix.length);
        break;
      }
    }
    return cleaned.split('_').map((word) {
      if (word.isEmpty) return '';
      return word[0].toUpperCase() + word.substring(1);
    }).join(' ');
  }

  String _cleanItemName(String raw) {
    if (raw.isEmpty || !raw.contains('_')) return raw;
    var cleaned = raw;
    for (final prefix in ['upgrade_', 'ability_', 'mod_', 'citadel_']) {
      if (cleaned.startsWith(prefix)) {
        cleaned = cleaned.substring(prefix.length);
        break;
      }
    }
    return cleaned.split('_').map((word) {
      if (word.isEmpty) return '';
      return word[0].toUpperCase() + word.substring(1);
    }).join(' ');
  }

  List<int> _extractBuildAbilityIds(Map<String, dynamic> build) {
    final details =
        (build['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    final categories = details['mod_categories'] as List? ?? const [];
    return categories
        .whereType<Map>()
        .expand((category) => category['mods'] as List? ?? const [])
        .whereType<Map>()
        .map((mod) => _asInt(mod['ability_id']))
        .where((id) => id > 0)
        .toList();
  }

  bool _isPurchasable(Map<String, dynamic> item) =>
      item['type'] == 'upgrade' && _asInt(item['cost']) > 0;

  ItemData _toItemData(Map<String, dynamic> item) => ItemData(
        id: _asInt(item['id']),
        className: '${item['class_name'] ?? ''}',
        name: _cleanItemName('${item['name'] ?? ''}'),
        cost: _asInt(item['cost']),
        imageUrl: '${item['image_webp'] ?? item['image'] ?? ''}',
        slotType: '${item['item_slot_type'] ?? ''}',
        tier: _asInt(item['item_tier']),
        isActive: item['is_active_item'] == true,
      );

  String _mapRegion(String? region) => switch (region?.toLowerCase()) {
        'eu' || 'europe' => 'Europe',
        'asia' => 'Asia',
        'sa' || 'south america' || 'samerica' => 'SAmerica',
        'oceania' || 'oce' => 'Oceania',
        _ => 'NAmerica',
      };

  double _statValue(Object? stat) =>
      stat is Map ? _asDouble(stat['value']) : _asDouble(stat);

  int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse('$value') ?? 0;
  }

  double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }

  double _round(num value) => double.parse(value.toStringAsFixed(1));

  String? _timestampToIso(int timestamp) {
    if (timestamp <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(timestamp * 1000)
        .toIso8601String();
  }
}

class _CacheEntry {
  _CacheEntry(this.data, this.fetchedAt);

  final dynamic data;
  final DateTime fetchedAt;

  bool isExpired(DateTime now) =>
      now.difference(fetchedAt) >= const Duration(minutes: 5);
}
