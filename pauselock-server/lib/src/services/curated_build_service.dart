import 'dart:convert';

import 'package:pauselock_server/src/api_exception.dart';
import 'package:pauselock_server/src/services/auth_store.dart';

/// Persistent editorial build guides, keyed by the live hero's numeric ID.
/// Upstream build IDs remain references only; they never identify a guide.
class CuratedBuildService {
  CuratedBuildService(this._store, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  static const schemaVersion = 1;
  static const storageName = 'curated_builds';
  final AuthStore _store;
  final DateTime Function() _now;
  Map<String, dynamic> _document = _emptyDocument();
  Future<void> _mutationQueue = Future<void>.value();

  static Map<String, dynamic> _emptyDocument() => {
        'schemaVersion': schemaVersion,
        'updatedAt': null,
        'updatedBy': null,
        'builds': <dynamic>[],
      };

  Future<void> initialize() async {
    final stored = _store.readStrict(storageName);
    if (stored == null) {
      _document = _emptyDocument();
      return;
    }
    _document = _validateDocument(stored);
  }

  Map<String, dynamic> getDocument() => _copy(_document);

  Map<String, dynamic> publicDocument() => {
        'schemaVersion': schemaVersion,
        'updatedAt': _document['updatedAt'],
        'builds': (_document['builds'] as List)
            .whereType<Map>()
            .where((build) => build['published'] == true)
            .map((build) => _copy(build))
            .toList(),
      };

  Map<String, dynamic>? findByHeroId(int heroId, {bool admin = false}) {
    final build = (_document['builds'] as List)
        .whereType<Map>()
        .where((build) => build['heroId'] == heroId)
        .firstOrNull;
    if (build == null || (!admin && build['published'] != true)) return null;
    return _copy(build);
  }

  Future<Map<String, dynamic>> replaceDocument(
    Object? input, {
    required int actorId,
  }) async {
    final candidate = _validateDocument(input);
    return _serialized(() async {
      final previous = _document;
      candidate['updatedAt'] = _now().toUtc().toIso8601String();
      candidate['updatedBy'] = actorId;
      _document = candidate;
      try {
        await _store.write(storageName, candidate);
      } catch (_) {
        _document = previous;
        rethrow;
      }
      return getDocument();
    });
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final operation = _mutationQueue.then((_) => action());
    _mutationQueue = operation.then((_) {}, onError: (_) {});
    return operation;
  }

  static Map<String, dynamic> _validateDocument(Object? input) {
    if (input is! Map) _badRequest('The build document must be a JSON object.');
    if (input['schemaVersion'] != schemaVersion) {
      _badRequest(
          'Only curated build schemaVersion $schemaVersion is supported.');
    }
    if (input['builds'] is! List) {
      _badRequest('The builds field must be an array.');
    }
    final builds = input['builds'] as List;
    if (builds.length > 100)
      _badRequest('At most 100 curated guides are allowed.');
    final heroIds = <int>{};
    final validated = <Map<String, dynamic>>[];
    for (final raw in builds) {
      final build = _validateBuild(raw);
      if (!heroIds.add(build['heroId'] as int)) {
        _badRequest('Each hero can have only one curated guide.');
      }
      validated.add(build);
    }
    return {
      'schemaVersion': schemaVersion,
      'updatedAt': input['updatedAt'],
      'updatedBy': input['updatedBy'],
      'builds': validated,
    };
  }

  static Map<String, dynamic> _validateBuild(Object? raw) {
    if (raw is! Map) _badRequest('Each curated build must be an object.');
    final heroId = _positive(raw['heroId'], 'heroId');
    final name = _text(raw['buildName'], 'buildName', maximum: 100);
    final description = _text(raw['description'], 'description', maximum: 1000);
    final playstyle = _text(raw['playstyle'], 'playstyle', maximum: 240);
    final referenceBuildId =
        _positive(raw['referenceBuildId'], 'referenceBuildId');
    final source = raw['source'];
    if (source is! Map) _badRequest('Each build needs a source object.');
    final sourceName = _text(source['name'], 'source name', maximum: 120);
    final sourceUrl = _text(source['url'], 'source URL', maximum: 500);
    final uri = Uri.tryParse(sourceUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      _badRequest('Source URLs must use HTTPS without embedded credentials.');
    }
    final phases = raw['phases'];
    if (phases is! Map)
      _badRequest('Each build needs early, mid, and late phases.');
    final phaseResult = <String, dynamic>{};
    for (final phase in ['early', 'mid', 'late']) {
      final group = phases[phase];
      if (group is! Map) _badRequest('Missing $phase game item groups.');
      for (final key in ['core', 'optional']) {
        if (group[key] is! List) _badRequest('$phase $key must be an array.');
        if ((group[key] as List).length > 20 ||
            (key == 'core' && (group[key] as List).isEmpty)) {
          _badRequest('$phase $key must contain 1–20 items.');
        }
      }
      phaseResult[phase] = {
        'core': _validateItems(group['core'] as List),
        'optional': _validateItems(group['optional'] as List),
      };
    }
    final skillOrder = raw['skillOrder'];
    if (skillOrder is! List || skillOrder.length != 16) {
      _badRequest('skillOrder must contain exactly 16 levels.');
    }
    final levels = <Map<String, dynamic>>[];
    for (var i = 0; i < skillOrder.length; i++) {
      final rawLevel = skillOrder[i];
      if (rawLevel is! Map) _badRequest('Each skill level must be an object.');
      final ability = rawLevel['ability'];
      if (ability is! String || !RegExp(r'^ability[1-4]$').hasMatch(ability)) {
        _badRequest('Skill levels reference ability1 through ability4.');
      }
      final tier = rawLevel['tier'];
      final unlock = rawLevel['unlock'];
      if (tier is! int || tier < 0 || tier > 3 || unlock is! bool) {
        _badRequest('Invalid skill tier or unlock at level ${i + 1}.');
      }
      if ((unlock && tier != 0) || (!unlock && (tier < 1 || tier > 3))) {
        _badRequest(
            'Skill unlocks and tiers are inconsistent at level ${i + 1}.');
      }
      levels.add({'ability': ability, 'tier': tier, 'unlock': unlock});
    }
    final abilities = <String, dynamic>{};
    for (var i = 1; i <= 4; i++) {
      final key = 'ability$i';
      final ability = raw['abilities'] is Map ? raw['abilities'][key] : null;
      if (ability is! Map) _badRequest('Missing $key metadata.');
      final cooldown = ability['cooldown']?.toString() ?? '';
      if (cooldown.length > 20) _badRequest('Ability cooldown is too long.');
      final stats = <Map<String, dynamic>>[];
      if (ability['stats'] is! List || (ability['stats'] as List).length > 10) {
        _badRequest('Ability stats must be an array of at most 10 entries.');
      }
      for (final stat in ability['stats'] as List) {
        if (stat is! Map) _badRequest('Ability stats must be objects.');
        stats.add({
          'label': _text(stat['label'], 'stat label', maximum: 80),
          'value': _text(stat['value'], 'stat value', maximum: 80),
        });
      }
      final tiers = <Map<String, dynamic>>[];
      if (ability['tiers'] is! List || (ability['tiers'] as List).length != 3) {
        _badRequest('Each ability needs three upgrade descriptions.');
      }
      for (final tier in ability['tiers'] as List) {
        if (tier is! Map) _badRequest('Ability upgrades must be objects.');
        tiers.add({
          'tier': _positive(tier['tier'], 'ability tier'),
          'description':
              _text(tier['description'], 'ability upgrade', maximum: 400),
        });
      }
      abilities[key] = {
        'name': _text(ability['name'], 'ability name', maximum: 100),
        'description': _optionalText(
            ability['description'], 'ability description',
            maximum: 1200),
        'cooldown': cooldown,
        'stats': stats,
        'tiers': tiers,
      };
    }
    return {
      'heroId': heroId,
      'buildName': name,
      'description': description,
      'playstyle': playstyle,
      'referenceBuildId': referenceBuildId,
      'source': {'name': sourceName, 'url': sourceUrl},
      'published': raw['published'] == true,
      'phases': phaseResult,
      'skillOrder': levels,
      'abilities': abilities,
    };
  }

  static List<Map<String, dynamic>> _validateItems(List items) {
    return items.map((raw) {
      if (raw is! Map) _badRequest('Build items must be objects.');
      return {
        'itemId': _positive(raw['itemId'], 'itemId'),
        'note': _optionalText(raw['note'], 'item note', maximum: 300),
        'imbueAbility': raw['imbueAbility']?.toString() ?? '',
      };
    }).toList();
  }

  static String _optionalText(Object? value, String field,
      {required int maximum}) {
    if (value == null) return '';
    if (value is! String || value.length > maximum) {
      _badRequest('$field must contain at most $maximum characters.');
    }
    return value.trim();
  }

  static int _positive(Object? value, String field) {
    if (value is! int || value <= 0)
      _badRequest('$field must be a positive integer.');
    return value;
  }

  static String _text(Object? value, String field, {required int maximum}) {
    if (value is! String || value.trim().isEmpty || value.length > maximum) {
      _badRequest('$field must contain 1–$maximum characters.');
    }
    return value.trim();
  }

  static Never _badRequest(String message) {
    throw ApiException(400, message);
  }

  static Map<String, dynamic> _copy(Map value) =>
      jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
}
