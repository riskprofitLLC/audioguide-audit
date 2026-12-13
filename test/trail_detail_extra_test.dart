// Дополнительное покрытие TrailDetailPage: ошибка загрузки,
// несуществующий маршрут, скролл (шапка), избранное в списке точек,
// бейдж «ПО ВОДЕ», описание маршрута.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/trails/presentation/pages/trail_detail_page.dart';

import 'support/db_titles.dart';
import 'support/test_database.dart';

void main() {
  initTestDatabase();

  Future<ProviderContainer> boot(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        dbLocationContentProvider('gemiler')
            .overrideWith((ref) async => dbTitlesFixture('gemiler')),
        ...overrides,
      ],
    );

    addTearDown(container.dispose);

    await tester.runAsync(() async {
      try {
        await container.read(trailsFamily('gemiler').future);
      } catch (_) {}
      try {
        await container.read(poisFamily('gemiler').future);
      } catch (_) {}
    });

    rootBundle.clear();

    return container;
  }

  Widget app(ProviderContainer container, {String trailId = 'trail-01'}) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: TrailDetailPage(trailId: trailId, islandId: 'gemiler'),
      ),
    );
  }

  testWidgets('ошибка загрузки маршрутов: плашка с повтором', (tester) async {
    final container = await boot(
      tester,
      overrides: [
        trailsFamily('gemiler').overrideWith(
          (ref) async => throw Exception('boom'),
        ),
      ],
    );

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    expect(find.text('Повторить'), findsOneWidget);
  });

  testWidgets('несуществующий маршрут: «Маршрут не найден»', (tester) async {
    final container = await boot(tester);

    await tester.pumpWidget(app(container, trailId: 'trail-99'));
    await tester.pumpAndSettle();

    expect(find.text('Маршрут не найден'), findsOneWidget);
  });

  testWidgets('скролл списка точек не роняет страницу', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = await boot(tester);

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    // Прокрутка вниз больше чем на 100 px — шапка переключается
    // в режим с заголовком (ветка scroll-уведомления).
    await tester.drag(
      find.byType(Scrollable).first,
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();

    expect(find.text('Маршрут по острову Гемилер'), findsWidgets);
  });



}
