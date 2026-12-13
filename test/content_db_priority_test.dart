// C6: статья точки берётся из БД ВЫБРАННОГО языка; языковой пак — только
// кеш/фолбэк. Ранний return до чтения БД убран: для ru-RU (пак = null)
// список точек тоже получает контент БД.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/content/models/lang_pack.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';
import 'package:island_guide/features/content/services/stress_marks.dart';

import 'support/test_database.dart';

DbLocationContent dbContent() => const DbLocationContent(
      island: 'gemiler',
      lang: 'ru-RU',
      sentences: [],
      texts: {
        'poi-01': DbPoiText(
          title: 'Заголовок из БД',
          article: 'Статья из БД. Второе предложение статьи.',
        ),
      },
      stress: [
        StressMark(
          poi: 'poi-01',
          word: 'Статья',
          sentence: 1,
          color: StressMarkColor.red,
          letter: 'а',
        ),
        StressMark(
          poi: 'poi-01',
          word: 'Второе',
          sentence: 2,
          color: StressMarkColor.blue,
          letter: 'о'),
      ],
    );

ProviderContainer makeContainer({required bool withPack}) {
  final overrides = <Override>[
    currentIslandIdProvider.overrideWith((_) => 'gemiler'),
    dbLocationContentProvider('gemiler').overrideWith((ref) async => dbContent()),
    if (withPack) ...[
      activePackLocaleProvider.overrideWith((ref) => 'en-US'),
      activePackProvider.overrideWith((ref) async => null),
      packPoisProvider('gemiler').overrideWith((ref) async => {
            'poi-01': PackPoiEntry.fromJson(const {
              'id': 'poi-01',
              'title': 'English title',
              'description': 'English short.',
              'text': 'Full english article from pack.',
              'audio': 'way/poi-01.mp3',
              'audioMs': 42000,
            }),
          }),
    ] else
      activePackLocaleProvider.overrideWith((ref) => null),
  ];
  final container = ProviderContainer(overrides: overrides);
  addTearDown(container.dispose);
  return container;
}

void main() {
  initTestDatabase();

  group('C6 — БД primero', () {
    test('статья из БД, а не из пака (пак активен)', () async {
      final container = makeContainer(withPack: true);

      final blocks =
          await container.read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01')).future);

      expect(blocks, isNotNull);
      expect(blockPlainText(blocks!.first), contains('Статья из БД'));
      expect(blockPlainText(blocks.first), isNot(contains('english')));
    });

    test('статья из БД отдаётся читателю БЕЗ окраски ударений', () async {
      // Решение владельца 30.11.2026: красные/синие буквы видит только
      // администратор в админке — читательские блоки окраски не несут.
      final container = makeContainer(withPack: false);

      final blocks =
          await container.read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01')).future);

      final span = mdBlockTextSpan(blocks!.first);
      final colored = <TextSpan>[];

      void walk(InlineSpan s) {
        if (s is TextSpan) {
          if (s.style?.color != null) colored.add(s);
          s.children?.forEach(walk);
        }
      }

      walk(span);

      expect(colored, isEmpty);
    });

    // Находка audit3-ui V3: фолбэк статьи на языковой пак противоречил
    // инварианту «статья только из БД». В живом паке текстов точек нет,
    // поэтому ветка всегда давала null — мёртвый код, который при первом
    // же появлении текста в паке молча показал бы его вместо ошибки.
    test('нет статьи в БД — null, даже если пак несёт текст', () async {
      final container = ProviderContainer(
        overrides: [
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
          dbLocationContentProvider('gemiler').overrideWith(
              (ref) async => const DbLocationContent(
                    island: 'gemiler',
                    lang: 'en-US',
                    sentences: [],
                    texts: {},
                  )),
          activePackLocaleProvider.overrideWith((ref) => 'en-US'),
          activePackProvider.overrideWith((ref) async => null),
          packPoisProvider('gemiler').overrideWith((ref) async => {
                'poi-01': PackPoiEntry.fromJson(const {
                  'id': 'poi-01',
                  'text': 'Full english article from pack.',
                }),
              }),
        ],
      );

      addTearDown(container.dispose);

      final text = await container
          .read(poiFullTextProvider((islandId: 'gemiler', poiId: 'poi-01'))
              .future);

      expect(text, isNull,
          reason: 'источник статьи один — БД; пак текстов точек не несёт');

      final blocks = await container
          .read(poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01'))
              .future);

      expect(blocks, isNull);
    });

    test('ru-RU (пак = null): список точек получает контент БД', () async {
      // Прежде ранний return до чтения БД оставлял бундловый заголовок.
      final container = makeContainer(withPack: false);

      final pois = await container.read(poisFamily('gemiler').future);
      final poi = pois.firstWhere((p) => p.id == 'poi-01');

      expect(poi.title, 'Заголовок из БД');
    });
  });
}
