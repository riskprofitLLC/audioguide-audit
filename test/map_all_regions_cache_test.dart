import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/map/services/map_all_regions_cache.dart';

void main() {
  group('allRegionsCacheUsable', () {
    test('готовый пакет того же языка годен', () {
      expect(
        allRegionsCacheUsable(
          hasBundle: true,
          bundleLang: 'ru-RU',
          currentLang: 'ru-RU',
        ),
        isTrue,
      );
    });

    test('пакет чужого языка негоден — подписи остались бы прежними', () {
      expect(
        allRegionsCacheUsable(
          hasBundle: true,
          bundleLang: 'en-US',
          currentLang: 'ru-RU',
        ),
        isFalse,
      );
    });

    test('без пакета годен ничего', () {
      expect(
        allRegionsCacheUsable(
          hasBundle: false,
          bundleLang: null,
          currentLang: 'ru-RU',
        ),
        isFalse,
      );
    });

    test('язык пакета неизвестен — пересобираем', () {
      expect(
        allRegionsCacheUsable(
          hasBundle: true,
          bundleLang: null,
          currentLang: 'ru-RU',
        ),
        isFalse,
      );
    });
  });

  group('shouldApplyAllRegionsBundle', () {
    test('свой язык на живой карте — применяем', () {
      expect(
        shouldApplyAllRegionsBundle(
          mounted: true,
          showAllRegions: true,
          langAtStart: 'en-US',
          currentLang: 'en-US',
        ),
        isTrue,
      );
    });

    test('язык сменился, пока шла догрузка — результат устарел', () {
      expect(
        shouldApplyAllRegionsBundle(
          mounted: true,
          showAllRegions: true,
          langAtStart: 'en-US',
          currentLang: 'ru-RU',
        ),
        isFalse,
      );
    });

    test('карта ушла из дерева — не применяем', () {
      expect(
        shouldApplyAllRegionsBundle(
          mounted: false,
          showAllRegions: true,
          langAtStart: 'ru-RU',
          currentLang: 'ru-RU',
        ),
        isFalse,
      );
    });

    test('режим одной локации — не применяем', () {
      expect(
        shouldApplyAllRegionsBundle(
          mounted: true,
          showAllRegions: false,
          langAtStart: 'ru-RU',
          currentLang: 'ru-RU',
        ),
        isFalse,
      );
    });
  });
}