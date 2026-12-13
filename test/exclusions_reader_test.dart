// Цепочка исключений предложений (tr-TR): DbLocationContent с exclusions →
// sentencesOf не отдаёт исключённые → провайдеры статьи не отдают их читателю.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';

import 'support/test_database.dart';

const _article =
    'Первое предложение статьи. Второе предложение статьи. Третье предложение статьи.';

DbLocationContent dbWithExclusions() => const DbLocationContent(
      island: 'gemiler',
      lang: 'tr-TR',
      sentences: [
        DbSentence(poi: 'poi-01', sentence: 1, text: 'Birinci cümle.'),
        DbSentence(poi: 'poi-01', sentence: 2, text: 'İkinci cümle.'),
        DbSentence(poi: 'poi-01', sentence: 3, text: 'Üçüncü cümle.'),
      ],
      texts: {
        'poi-01': DbPoiText(title: 'Başlık', article: _article),
      },
      exclusions: {
        'poi-01': [2],
      },
    );

ProviderContainer makeContainer(DbLocationContent db) {
  final container = ProviderContainer(overrides: [
    currentIslandIdProvider.overrideWith((_) => 'gemiler'),
    activePackLocaleProvider.overrideWith((ref) => null),
    dbLocationContentProvider('gemiler').overrideWith((ref) async => db),
  ]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  initTestDatabase();

  test('sentencesOf не возвращает исключённые предложения', () {
    final db = dbWithExclusions();
    final sentences = db.sentencesOf('poi-01');
    expect(sentences.map((s) => s.sentence), [1, 3]);
    expect(sentences.map((s) => s.text), isNot(contains('İkinci cümle.')));
  });

  test('poiFullTextProvider вырезает исключённое предложение из статьи',
      () async {
    final container = makeContainer(dbWithExclusions());

    final text = await container.read(
        poiFullTextProvider((islandId: 'gemiler', poiId: 'poi-01')).future);

    expect(text, isNotNull);
    expect(text, contains('Первое предложение статьи.'));
    expect(text, isNot(contains('Второе предложение статьи.')));
    expect(text, contains('Третье предложение статьи.'));
  });

  test('poiFullBlocksProvider не отдаёт исключённое предложение в блоках',
      () async {
    final container = makeContainer(dbWithExclusions());

    final blocks = await container.read(
        poiFullBlocksProvider((islandId: 'gemiler', poiId: 'poi-01')).future);

    expect(blocks, isNotNull);
    final plain = blocks!.map(blockPlainText).join('\n');
    expect(plain, contains('Первое предложение статьи.'));
    expect(plain, isNot(contains('Второе предложение статьи.')));
    expect(plain, contains('Третье предложение статьи.'));
  });

  test('исключение всех предложений статьи даёт null, а не пустую статью',
      () async {
    const all = DbLocationContent(
      island: 'gemiler',
      lang: 'tr-TR',
      sentences: [],
      texts: {
        'poi-01': DbPoiText(title: 'Başlık', article: _article),
      },
      exclusions: {
        'poi-01': [1, 2, 3],
      },
    );
    final container = makeContainer(all);

    final text = await container.read(
        poiFullTextProvider((islandId: 'gemiler', poiId: 'poi-01')).future);
    expect(text, isNull);
  });
}
