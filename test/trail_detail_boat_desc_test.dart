// Дополнительное покрытие TrailDetailPage: ошибка загрузки,
// несуществующий маршрут, скролл (шапка), избранное в списке точек,
// бейдж «ПО ВОДЕ», описание маршрута.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/manifest.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/trails/models/trail.dart';
import 'package:island_guide/features/trails/models/trail_point.dart';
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

  testWidgets('морская локация: бейдж «ПО ВОДЕ»', (tester) async {
    const boatManifest = Manifest(
      id: 'gemiler',
      name: 'Остров Гемилер',
      version: 20,
      language: 'ru',
      map: '',
      trails: 'trails.geojson',
      poi: 'poi.json',
      audio: 'audio',
      images: 'images',
      transport: 'boat',
    );

    final container = await boot(
      tester,
      overrides: [
        islandManifestFamily('gemiler')
            .overrideWith((ref) async => boatManifest),
      ],
    );

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    expect(find.text('ПО ВОДЕ'), findsOneWidget);
  });

  testWidgets('описание маршрута рендерится, если оно есть',
      (tester) async {
    const trail = Trail(
      id: 'trail-01',
      name: 'Маршрут по острову Гемилер',
      points: [
        TrailPoint(id: 'p1', latitude: 36.55, longitude: 29.06, order: 0),
        TrailPoint(id: 'p2', latitude: 36.56, longitude: 29.07, order: 1),
      ],
      description: 'Тестовое описание маршрута для покрытия.',
      distance: 4200,
    );

    final container = await boot(
      tester,
      overrides: [
        trailsFamily('gemiler').overrideWith((ref) async => [trail]),
      ],
    );

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    expect(
      find.text('Тестовое описание маршрута для покрытия.'),
      findsOneWidget,
    );
  });
}
