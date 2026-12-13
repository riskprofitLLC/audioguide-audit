// AU-X5: локация/регион вне каталога не должны ронять провайдеры и разбор
// `StateError('Bad state: No element')` — это был единственный источник такой
// ошибки в коде приложения (firstWhere по kRegions без orElse).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/providers/auto_audio_provider.dart';
import 'package:island_guide/features/content/models/lang_pack.dart';
import 'package:island_guide/features/content/models/manifest.dart';
import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/catalog_names.dart';
import 'package:island_guide/features/content/services/lang_pack_content.dart';
import 'package:island_guide/features/map/providers/map_provider.dart';
import 'package:island_guide/features/search/models/search_index_entry.dart';

Manifest _manifest(String id) => Manifest(
      id: id,
      name: id,
      country: 'TR',
      version: 1,
      language: 'ru',
      map: '',
      trails: 'trails.geojson',
      poi: 'poi.json',
      audio: 'audio',
      images: 'images',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('currentRegionProvider', () {
    test('неизвестный регион — первый каталога, а не StateError', () {
      final container = ProviderContainer(
        overrides: [
          currentRegionIdProvider.overrideWith((_) => 'karacaoren'),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(currentRegionProvider), same(kRegions.first));
    });

    test('известный регион отдаётся как есть', () {
      final container = ProviderContainer(
        overrides: [
          currentRegionIdProvider.overrideWith((_) => 'lykia'),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(currentRegionProvider).id, 'lykia');
    });
  });

  group('mapStyleFamily', () {
    test('локация вне каталога — null (бумажный фон), а не StateError', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final style = await container.read(mapStyleFamily('karacaoren').future);
      expect(style, isNull);
    });
  });

  group('nearbyLocationIds (автогид)', () {
    test('манифест локации вне каталога не кандидат и не роняет поток', () {
      final ids = nearbyLocationIds(
        locationManifests: [_manifest('karacaoren'), _manifest('gemiler')],
        regionManifests: const {},
        latitude: 36.0,
        longitude: 29.0,
        radiusMeters: 100000,
      );

      // gemiler без границ тоже не кандидат, но падения нет вовсе.
      expect(ids, isEmpty);
    });
  });

  group('applyPackToSearchEntries', () {
    test('запись локации вне каталога остаётся без изменений', () {
      const stale = SearchIndexEntry(
        kind: SearchEntryKind.location,
        locationId: 'gemiler',
        id: 'karacaoren',
        title: 'Караджаорен',
        subtitle: 'Кария · Караджаорен',
      );

      final out = applyPackToSearchEntries(
        [stale],
        LangPackManifest.fromJson(const {
          'locale': 'en-US',
          'meta': {
            'locations': {'karacaoren': 'Karacaoren'},
            'regions': {'caria': 'Caria'},
          },
          'locations': <String, Object>{},
        }),
        const {},
      );

      expect(out.single.title, 'Караджаорен');
      expect(out.single.subtitle, 'Кария · Караджаорен');
    });

    test('poi локации вне каталога — подзаголовок не подменяется', () {
      const stalePoi = SearchIndexEntry(
        kind: SearchEntryKind.poi,
        locationId: 'karacaoren',
        id: 'poi-01',
        subtitle: 'Кария · Караджаорен',
      );

      final out = applyPackToSearchEntries(
        [stalePoi],
        LangPackManifest.fromJson(const {
          'locale': 'en-US',
          'meta': {'locations': {'gemiler': 'Gemiler'}},
          'locations': <String, Object>{},
        }),
        const {},
      );

      expect(out.single.subtitle, 'Кария · Караджаорен');
    });
  });

  group('parseCatalogNamesJson', () {
    test('локация вне каталога — без ключа региона, остальной разбор жив', () {
      final names = parseCatalogNamesJson(
        '''
{"items":[
 {"kind":"location","id":"karacaoren","title":"Караджаорен","subtitle":"Кария · Караджаорен"},
 {"kind":"trail","id":"trail-01","title":"Маршрут Караджаорена"}
]}
''',
        locationId: 'karacaoren',
      );

      // Ключ РЕГИОНА не выдумывается: сопоставлять не с чем.
      expect(names.regions, isEmpty);
      // А вот маршрут той же локации обязан разобраться: иначе
      // regionOfLocation бросил бы StateError и внешний catch съел бы
      // ВЕСЬ индекс (мутация «вернули regionOfLocation» ловится здесь).
      expect(names.trails['karacaoren/trail-01'], 'Маршрут Караджаорена');
    });

    test('известная локация — имя из индекса попадает в каталог', () {
      final names = parseCatalogNamesJson(
        '''
{"items":[
 {"kind":"location","id":"gemiler","title":"Гемилер","subtitle":"Залив Фетхие"}
]}
''',
        locationId: 'gemiler',
      );

      expect(names.locationName('gemiler'), 'Гемилер');
    });
  });
}