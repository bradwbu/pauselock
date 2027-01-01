import 'package:pauselock_server/src/api_exception.dart';
import 'package:pauselock_server/src/services/auth_store.dart';
import 'package:pauselock_server/src/services/curated_build_service.dart';
import 'package:test/test.dart';

Map<String, dynamic> guide(int heroId) => {
      'heroId': heroId,
      'buildName': 'Test Guide',
      'description': 'Curated test guide.',
      'playstyle': 'Test playstyle',
      'referenceBuildId': 123,
      'source': {'name': 'Test', 'url': 'https://example.com/guide'},
      'published': true,
      'phases': {
        for (final phase in ['early', 'mid', 'late'])
          phase: {
            'core': [
              {'itemId': 1, 'note': 'Core item', 'imbueAbility': ''},
            ],
            'optional': [
              {'itemId': 2, 'note': 'Situational', 'imbueAbility': 'Ability'},
            ],
          },
      },
      'skillOrder': [
        for (var level = 1; level <= 16; level++)
          {
            'ability': 'ability${(level % 4) + 1}',
            'tier': level % 4 == 0 ? 1 : 0,
            'unlock': level % 4 != 0,
          },
      ],
      'abilities': {
        for (var i = 1; i <= 4; i++)
          'ability$i': {
            'name': 'Ability $i',
            'description': 'Description',
            'cooldown': '10s',
            'stats': [
              {'label': 'Damage', 'value': '10'},
            ],
            'tiers': [
              for (var tier = 1; tier <= 3; tier++)
                {'tier': tier, 'description': 'Upgrade $tier'},
            ],
          },
      },
    };

Map<String, dynamic> document(List<Map<String, dynamic>> builds) => {
      'schemaVersion': 1,
      'updatedAt': null,
      'updatedBy': null,
      'builds': builds,
    };

void main() {
  late AuthStore store;
  late CuratedBuildService service;

  setUp(() async {
    store = AuthStore.memory();
    service = CuratedBuildService(store);
    await service.initialize();
  });

  test('catalog persists and reads published guides by hero ID', () async {
    await service.replaceDocument(document([guide(1)]), actorId: 1);
    final loaded = CuratedBuildService(store);
    await loaded.initialize();
    expect(loaded.publicDocument()['builds'], hasLength(1));
    expect(loaded.findByHeroId(1)?['buildName'], 'Test Guide');
    expect(loaded.findByHeroId(99), isNull);
  });

  test('duplicate hero IDs and malformed skill orders are rejected', () async {
    await expectLater(
      service.replaceDocument(document([guide(1), guide(1)]), actorId: 1),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 400)),
    );
    final invalid = guide(1);
    invalid['skillOrder'] = [];
    await expectLater(
      service.replaceDocument(document([invalid]), actorId: 1),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 400)),
    );
    expect(service.publicDocument()['builds'], isEmpty);
  });

  test('returned documents cannot mutate storage and metadata is audited',
      () async {
    final saved =
        await service.replaceDocument(document([guide(1)]), actorId: 42);
    expect(saved['updatedBy'], 42);
    final copy = service.getDocument();
    copy['builds'][0]['phases']['early']['core'][0]['note'] = 'Changed';
    expect(
      service.findByHeroId(1)?['phases']['early']['core'][0]['note'],
      'Core item',
    );
  });

  test('unpublished guides are hidden from public readers', () async {
    final draft = guide(1)..['published'] = false;
    await service.replaceDocument(document([draft]), actorId: 1);
    expect(service.publicDocument()['builds'], isEmpty);
    expect(service.findByHeroId(1), isNull);
    expect(service.findByHeroId(1, admin: true), isNotNull);
  });
}
