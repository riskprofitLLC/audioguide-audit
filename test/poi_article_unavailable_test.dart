// V2 audit3-ui: пустая БД у читателя давала молча пустую статью
// (`SizedBox.shrink()`), а не понятную ошибку. Страница POI теперь рисует
// единый StatePlaceholder с действием «Повторить»; два случая различаются:
// БД недоступна вовсе и статьи в ответе ещё нет.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/poi/presentation/pages/poi_detail_page.dart';
import 'package:island_guide/l10n/app_localizations.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  testWidgets('нет статьи в БД — плашка «Статья недоступна» с «Повторить»',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        activePackLocaleProvider.overrideWith((ref) => null),
        dbLocationContentProvider('gemiler').overrideWith((ref) async =>
            const DbLocationContent(
              island: 'gemiler',
              lang: 'ru-RU',
              sentences: [],
              texts: {},
              stress: [],
            )),
      ],
    );

    addTearDown(container.dispose);
    addTearDown(tester.view.reset);

    // Инвариант контент-тестов: провайдер прогреваем в реальной зоне,
    // иначе его Future не завершается под FakeAsync.
    await tester.runAsync(() async {
      await container.read(poisFamily('gemiler').future);
      await container
          .read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01'))
              .future);
    });



    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: PoiDetailPage(poiId: 'poi-01', islandId: 'gemiler'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ru = await AppLocalizations.delegate.load(const Locale('ru'));

    // Страница — ListView: секция статьи ниже экрана, доводим её в кадр.
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(find.text(ru.poiArticleUnavailable), findsOneWidget);
    expect(find.text(ru.poiArticleUnavailableHint), findsOneWidget);
    expect(find.widgetWithText(FilledButton, ru.retry), findsOneWidget);
  });

  testWidgets('«Повторить» перечитывает провайдер статьи', (tester) async {
    var calls = 0;

    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        activePackLocaleProvider.overrideWith((ref) => null),
        dbLocationContentProvider('gemiler').overrideWith((ref) async {
          calls++;

          return const DbLocationContent(
            island: 'gemiler',
            lang: 'ru-RU',
            sentences: [],
            texts: {},
            stress: [],
          );
        }),
      ],
    );

    addTearDown(container.dispose);
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await container.read(poisFamily('gemiler').future);
      await container
          .read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01'))
              .future);
    });

    final before = calls;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: PoiDetailPage(poiId: 'poi-01', islandId: 'gemiler'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ru = await AppLocalizations.delegate.load(const Locale('ru'));

    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, ru.retry));
    await tester.pumpAndSettle();

    expect(calls, greaterThan(before),
        reason: 'повтор обязан перечитать контент локации из БД');
  });
}