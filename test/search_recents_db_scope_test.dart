// TASK SEARCH-INDEX-NO-TEXTS: «Недавние» в дереве навигации берут названия
// точек из БД, но НЕ тянут контент всего каталога.
//
// До правки блок «недавних» смотрел на провайдер поиска, который грузит
// контент ВСЕХ 12 локаций: открытие дерева с историей скачивало мегабайты
// ради пяти строк. Теперь контент читается только для локаций самих
// «недавних» записей.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/app.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/search/providers/search_providers.dart';
import 'package:island_guide/features/settings/providers/settings_providers.dart';

import 'support/db_content_overrides.dart';
import 'support/db_titles.dart';
import 'support/open_tree_sheet.dart';
import 'support/test_database.dart';

/// Контент БД по локациям + запись факта обращения к каждой.
///
/// Оверрайд семейства фиксирует, за содержимым каких именно локаций
/// обратился UI — это и есть проверка объёма загрузки.
final requestedIslands = <String>[];

List<Override> recordingDbOverrides() {
  final titles = <String, Map<String, String>>{};
  for (final entry in kDbPoiTitles.entries) {
    final title = entry.value['ru-RU'];
    if (title == null) continue;
    final parts = entry.key.split('/');
    titles.putIfAbsent(parts.first, () => {})[parts.last] = title;
  }

  return [
    for (final island in titles.keys)
      dbLocationContentProvider(island).overrideWith((ref) async {
        requestedIslands.add(island);
        return dbContentWithTitles(island, titles[island]!);
      }),
  ];
}

void main() {
  initTestDatabase();

  testWidgets('«Недавние» грузят контент БД только своих локаций',
      (WidgetTester tester) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        ...recordingDbOverrides(),
      ],

    );

    addTearDown(container.dispose);

    // История: точка Гемилера и точка Антальи — две локации, не весь каталог.
    container.read(recentItemsProvider.notifier).push('poi:gemiler:poi-01');
    container.read(recentItemsProvider.notifier).push('poi:antalya:poi-01');

    await tester.runAsync(() async {
      await container.read(regionsProvider.future);
      await container.read(islandsProvider.future);
      await container.read(searchIndexProvider.future);
      await container.read(poisFamily('gemiler').future);
      await container.read(trailsFamily('gemiler').future);
      // Контент «недавних» локаций греем здесь же (под FakeAsync провайдер
      // не завершится).
      await container.read(
        dbContentForIslandsProvider(dbIslandsKey(['gemiler', 'antalya']))
            .future,
      );
    });

    rootBundle.clear();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const IslandGuideApp(),
      ),
    );

    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    await openTreeSheetFromShell(tester);

    // Строка «недавней» точки Гемилера несёт название ИЗ БД — в индексе
    // названий точек нет вовсе.
    expect(
      find.byKey(const ValueKey('recent-poi-gemiler-poi-01')),
      findsOneWidget,
      reason: '«недавние» показывают точку с названием из БД',
    );

    expect(find.textContaining('Вход на остров Гемилер'), findsWidgets);

    // Контент БД просили только у локаций истории — не у всего каталога.
    expect(
      requestedIslands.toSet(),
      {'gemiler', 'antalya'},
      reason: '«недавние» не должны тянуть все 12 локаций',
    );
  });
}