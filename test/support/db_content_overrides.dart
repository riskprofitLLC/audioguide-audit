// Оверрайды контента БД для тестов поиска и дерева навигации.
//
// Названия точек и фрагменты описаний живут только в БД
// (TASK SEARCH-INDEX-NO-TEXTS): поисковый индекс несёт лишь метаданные.
// Тесты, которым нужна выдача поиска, подставляют контент локаций этим
// хелпером вместо сети. Локация без записи = null (нет сети и кеша) —
// её точки в выдачу не идут.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';

import 'db_titles.dart';

List<Override> dbContentOverrides([
  Map<String, DbLocationContent?> byIsland = const {},
]) =>
    [
      for (final id in kLocationIds)
        dbLocationContentProvider(id).overrideWith((ref) async => byIsland[id]),
    ];

/// Оверрайды контента БД по фикстуре названий точек (`kDbPoiTitles`,
/// снимок `content_meta.title` продовой БД) — названия языка бандла.
///
/// Нужно тестам поиска и дерева: индекс текстов точек не несёт, поэтому
/// без этих оверрайдов выдача пуста, а провайдер уходит в сеть.
List<Override> dbTitlesFixtureOverrides({
  String lang = 'ru-RU',
  Map<String, String> descriptions = const {},
}) {
  final byIsland = <String, Map<String, String>>{};
  for (final entry in kDbPoiTitles.entries) {
    final title = entry.value[lang];
    if (title == null) continue;
    final island = entry.key.split('/').first;
    byIsland.putIfAbsent(island, () => {})[entry.key.split('/').last] = title;
  }

  return dbContentOverrides({
    for (final entry in byIsland.entries)
      entry.key: dbContentWithTitles(
        entry.key,
        entry.value,
        sentencesByPoi: {
          for (final desc in descriptions.entries)
            if (entry.value.containsKey(desc.key)) desc.key: desc.value,
        },
      ),
  });
}

/// Контент одной локации из названий точек (и, если заданы, описаний).
DbLocationContent dbContentWithTitles(
  String island,
  Map<String, String> titlesByPoi, {
  Map<String, String> sentencesByPoi = const {},
}) {
  final sentences = <DbSentence>[];
  sentencesByPoi.forEach((poi, text) {
    sentences.add(DbSentence(poi: poi, sentence: 1, text: text));
  });

  return DbLocationContent(
    island: island,
    lang: 'ru-RU',
    sentences: sentences,
    texts: {
      for (final entry in titlesByPoi.entries)
        entry.key: DbPoiText(title: entry.value),
    },
  );
}