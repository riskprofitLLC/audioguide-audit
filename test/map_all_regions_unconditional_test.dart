// OR-20 (наблюдение прохода проверки): не было виджет-теста на
// требование владельца «объекты ВСЕХ локаций каталога присутствуют
// на карте всегда, где бы она ни открывалась». MapPage передаёт
// `showAllRegions: true` безусловно — режим одной локации убран,
// поэтому любая условность (по `?poi=`/`?trail=`/`?lat&lng`) —
// регрессия требования.
//
// Мутационная проверка: замена вызова на условный (например
// `widget.highlightPoiId == null ? true : false`) роняет тест в
// варианте с подсветкой точки.
//
// Контентный тест — ОДИН на файл (rootBundle под FakeAsync).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/map/presentation/pages/map_page.dart';
import 'package:island_guide/features/map/presentation/widgets/map_widget.dart';
import 'package:island_guide/features/map/providers/map_provider.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  testWidgets('MapPage передаёт showAllRegions безусловно', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        // Стиль — заглушка: реальный IO-стиль зовёт path_provider,
        // канала которого в тесте нет. Содержимое стиля для
        // проверки флага не важно.
        mapStyleFamily('gemiler').overrideWith(
          (ref) async => '{"version":8,"sources":{},"layers":[]}',
        ),
      ],
    );

    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container.read(regionsProvider.future);
      await container.read(islandsProvider.future);
      await container.read(trailsFamily('gemiler').future);
      await container.read(poisFamily('gemiler').future);
    });

    rootBundle.clear();

    // Явная камера во всех вариантах: MapLibreMap строится сразу,
    // не дожидаясь подгонки под маршруты локации.
    final variants = <(String, MapPage)>[
      (
        'обычная карта',
        const MapPage(
          lat: 36.55,
          lng: 29.07,
          zoom: 14.0,
          islandId: 'gemiler',
        ),
      ),
      (
        'подсветка точки (?poi=)',
        const MapPage(
          lat: 36.55,
          lng: 29.07,
          zoom: 14.0,
          islandId: 'gemiler',
          highlightPoiId: 'poi-03',
        ),
      ),
      (
        'подсветка маршрута (?trail=)',
        const MapPage(
          lat: 36.55,
          lng: 29.07,
          zoom: 14.0,
          islandId: 'gemiler',
          highlightTrailId: 'trail-01',
        ),
      ),
    ];

    for (final (name, page) in variants) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: page),
        ),
      );
      await tester.pumpAndSettle();

      final widget = tester.widget<MapWidget>(find.byType(MapWidget));

      expect(
        widget.showAllRegions,
        isTrue,
        reason:
            '$name: объекты всех локаций обязаны быть на карте '
            '(showAllRegions безусловно)',
      );
    }
  });
}