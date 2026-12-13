// Кнопка «Навигация по проекту» убрана с главной и с карты
// (решение владельца): на главной её место в шапке региона
// освободилось, на карте правый верхний кластер несёт только
// сканер QR. Шторка дерева остаётся доступной со страниц деталей
// POI/маршрута, а поиск с карты по-прежнему открывает её через
// вкладку «Поиск» — это и проверяем.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/app.dart';
import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  // Карта под FakeAsync не «устаканивается» (стиль грузит ассеты) —
  // качаем кадры шагами, как search_tab_test.
  Future<void> pumpFrames(WidgetTester tester, int times) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('кнопки дерева нет ни на главной, ни на карте', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;

    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
      ],
    );

    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container.read(regionsProvider.future);
      await container.read(islandsProvider.future);

      for (final id in kLocationIds) {
        await container.read(trailsFamily(id).future);
        await container.read(poisFamily(id).future);
      }
    });

    rootBundle.clear();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const IslandGuideApp(),
      ),
    );

    // Сплэш 900 мс → /home.
    await tester.pump(const Duration(milliseconds: 1200));
    await pumpFrames(tester, 3);

    expect(
      find.byTooltip('Навигация по проекту'),
      findsNothing,
      reason: 'на главной кнопки дерева больше нет',
    );

    // Вкладка «Карта» капсулы.
    await tester.tap(find.byKey(const ValueKey('capsule-destination-Карта')));
    await pumpFrames(tester, 5);

    expect(
      find.byTooltip('Навигация по проекту'),
      findsNothing,
      reason: 'на карте кнопки дерева больше нет — кластер несёт только QR',
    );
    expect(find.byKey(const ValueKey('qr-scan-button')), findsOneWidget);

    // Поиск с карты по-прежнему открывает шторку дерева.
    await tester.tap(find.byKey(const ValueKey('capsule-destination-Поиск')));
    await pumpFrames(tester, 5);

    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('Закрыть'), findsOneWidget);
  });
}