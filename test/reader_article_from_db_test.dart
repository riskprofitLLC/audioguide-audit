// TASK G: читатель получает статью из БД, когда текстовых файлов в
// бандле нет вовсе (content/*/*/text/**/*.md удалены 30.11.2026).
//
// Проверяем оба состояния: статья есть в БД — она и показывается;
// статьи нет ни в БД, ни в кеше пака — честный null, а не попытка
// прочитать несуществующий ассет. Офлайн-first не ломан: метаданные
// точки (координаты, категория, аудио) остаются бундловыми.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';

import 'support/test_database.dart';

const _article = 'Статья из БД Frankfurt. Второе предложение статьи.';

DbLocationContent dbWithArticle() => const DbLocationContent(
      island: 'gemiler',
      lang: 'ru-RU',
      sentences: [],
      texts: {
        'poi-01': DbPoiText(
          title: 'Заголовок из БД',
          article: _article,
        ),
      },
      stress: [],
    );

DbLocationContent dbWithoutArticle() => const DbLocationContent(
      island: 'gemiler',
      lang: 'ru-RU',
      sentences: [],
      texts: {},
      stress: [],
    );

ProviderContainer makeContainer(DbLocationContent? db) {
  final overrides = <Override>[
    currentIslandIdProvider.overrideWith((_) => 'gemiler'),
    activePackLocaleProvider.overrideWith((ref) => null),
    dbLocationContentProvider('gemiler')
        .overrideWith((ref) async => db),
  ];

  final container = ProviderContainer(overrides: overrides);
  addTearDown(container.dispose);

  return container;
}

void main() {
  initTestDatabase();

  test('статья точки приходит из БД без текстовых файлов в бандле', () async {
    final container = makeContainer(dbWithArticle());

    final blocks = await container
        .read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01'))
            .future);

    expect(blocks, isNotNull);
    expect(blockPlainText(blocks!.first), contains('Статья из БД Frankfurt'));
  });

  test('полный текст (сырой) тоже берётся из БД', () async {
    final container = makeContainer(dbWithArticle());

    final text = await container
        .read(poiFullTextProvider((islandId: 'gemiler', poiId: 'poi-01'))
            .future);

    expect(text, _article);
  });

  test('нет статьи в БД и нет пака — null, а не чтение отсутствующего ассета',
      () async {
    // Прежде провайдер падал на бандл-фолбэк (text/NN - *.md); файлов
    // больше нет, поэтому честная пустота.
    final container = makeContainer(dbWithoutArticle());

    final blocks = await container
        .read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01'))
            .future);

    expect(blocks, isNull);
  });

  test('офлайн-first не ломан: метаданные точки остаются бундловыми',
      () async {
    // Нет сети и нет кеша — статья пустая, но точка открывается:
    // координаты, категория и аудио лежат в poi.json/SQLite.
    final container = makeContainer(null);

    final pois = await container.read(poisFamily('gemiler').future);
    final poi = pois.firstWhere((p) => p.id == 'poi-01');

    expect(poi.latitude, isNotNull);
    expect(poi.longitude, isNotNull);
    expect(poi.category, isNotEmpty);

    final blocks = await container
        .read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01'))
            .future);

    expect(blocks, isNull);
  });
}