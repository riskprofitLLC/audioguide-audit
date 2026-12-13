// Центрирование двухколоночной раскладки страницы маршрута на
// широких экранах (баг владельца, web/desktop): ряд
// «галерея+карта | статья» должен стоять по центру окна, а не
// прижатым к левому краю. Замер на 1280 и 1920: левый и правый
// отступы ряда совпадают, ширина ряда не больше
// левая колонка (clamp … 440) + зазор 20 + статья 680.
//
// TODO: после коммита чужих правок в poi_detail_page.dart
// добавить сюда те же замеры для PoiDetailPage (ключ
// 'detail-wide-row' там уже стоит).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/trails/presentation/pages/trail_detail_page.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  testWidgets('Двухколоночный ряд деталей маршрута центрирован на 1280 и 1920',
      (tester) async {
    // Контент Гемилера (~55 КБ poi.json) не грузится под
    // FakeAsync — сеем в runAsync, читаем из кеша провайдеров
    // (паттерн tree_navigation_test, см. AGENTS.md).
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
      ],
    );

    addTearDown(container.dispose);
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await container.read(poisFamily('gemiler').future);
      await container.read(trailsFamily('gemiler').future);
    });

    rootBundle.clear();

    for (final width in [1280.0, 1920.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: TrailDetailPage(trailId: 'trail-01', islandId: 'gemiler'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.takeException(),
        isNull,
        reason: 'исключение на ширине $width',
      );

      final rowRect =
          tester.getRect(find.byKey(const ValueKey('detail-wide-row')));
      final leftMargin = rowRect.left;
      final rightMargin = width - rowRect.right;

      expect(
        (leftMargin - rightMargin).abs(),
        lessThan(1.0),
        reason: 'ряд не по центру на $width '
            '(left=$leftMargin, right=$rightMargin)',
      );
      expect(
        rowRect.width,
        lessThanOrEqualTo(440 + 20 + 680 + 1),
        reason: 'ширина ряда на $width не больше суммы колонок',
      );
    }
  });
}
