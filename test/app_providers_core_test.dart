// Провайдеры корня приложения: сервис-синглтоны отдаются как есть,
// а initErrorProvider читает AppInitializer.lastError — от него
// зависит баннер с кнопкой «Повторить» на главном экране.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/providers.dart';
import 'package:island_guide/core/services/app_initializer.dart';
import 'package:island_guide/core/services/database_service.dart';
import 'package:island_guide/features/map/services/map_glyphs_service.dart';
import 'package:island_guide/features/map/services/map_style_service.dart';
import 'package:island_guide/features/map/services/map_tile_service.dart';

void main() {
  group('сервис-провайдеры отдают синглтоны', () {
    test('все сервис-провайдеры отдают синглтоны', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(databaseServiceProvider),
        same(DatabaseService.instance),
      );
      expect(
        container.read(mapTileServiceProvider),
        same(MapTileService.instance),
      );
      expect(
        container.read(mapGlyphsServiceProvider),
        same(MapGlyphsService.instance),
      );
      expect(
        container.read(mapStyleServiceProvider),
        same(MapStyleService.instance),
      );
    });
  });

  group('initErrorProvider', () {
    tearDown(() => AppInitializer.lastError = null);

    test('при успешной инициализации ошибки нет', () {
      AppInitializer.lastError = null;

      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(initErrorProvider), isNull);
    });

    test('подхватывает ошибку инициализации для баннера', () {
      // Значение читается при создании провайдера: именно его главный
      // экран превращает в баннер с кнопкой «Повторить».
      final failure = StateError('disk I/O error');
      AppInitializer.lastError = failure;

      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(initErrorProvider), same(failure));
    });
  });
}