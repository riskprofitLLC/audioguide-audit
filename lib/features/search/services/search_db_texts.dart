/// Тексты точек для поиска — из БД, не из индекса
/// (TASK SEARCH-INDEX-NO-TEXTS).
///
/// Поисковый индекс локации несёт только метаданные точки
/// (id/номер/категория/координаты) и имена каталога: названия точек и
/// фрагменты описаний живут исключительно в БД. Читатель получает их из
/// того же ответа контента локации, что и статью, — с кешем устройства,
/// поэтому офлайн-first не ломается.
library;

import '../../content/services/db_content_service.dart';
import '../../../core/utils/sentence_splitter.dart';
import '../../../core/utils/stress_markup.dart';
import '../models/search_index_entry.dart';

/// Максимум символов фрагмента описания в поиске.
///
/// Совпадение «по описанию» не требует полного текста, а длинные строки
/// замедляют матчинг на каждое нажатие клавиши.
const int kSearchDescLimit = 320;

/// Фрагмент описания точки из данных БД: предложения склеиваются, при их
/// отсутствии — plain-текст статьи. Нет текста — null (совпадений «по
/// описанию» у такой точки нет).
///
/// [excluded] — номера предложений, исключённых из языка: статья-фолбэк
/// прогоняется через вырезание, иначе сниппет утечёт исключённым текстом.
String? searchDescFromDb({
  List<DbSentence>? sentences,
  String? article,
  Set<int> excluded = const {},
}) {
  final fromSentences = sentences == null || sentences.isEmpty
      ? null
      : sentences
          .where((s) => s.text.trim().isNotEmpty)
          .map((s) => s.text.trim())
          .join(' ');
  final cutArticle = article == null || excluded.isEmpty
      ? article
      : removeExcludedSentences(article, excluded);
  final source = fromSentences ?? cutArticle?.trim();
  if (source == null || source.isEmpty) return null;
  // Метки ударения (`+`) читателю не показываем.
  final clean = stripStressMarks(source);
  if (clean.length <= kSearchDescLimit) return clean;
  // Режем по границе слова: обрубок середины слова не находится по
  // обычному запросу и выглядит как битые данные.
  final cut = clean.lastIndexOf(RegExp(r'\s'), kSearchDescLimit);
  return cut <= 0 ? clean.substring(0, kSearchDescLimit) : clean.substring(0, cut);
}

/// Накладывает тексты точек из БД на записи поискового индекса.
///
/// Записи ТОЧЕК без названия в БД отбрасываются: выдать в поиске нечего
/// (дубля заголовков в бандле нет). Имена каталога (локации/маршруты) и
/// метаданные точек остаются как в индексе.
List<SearchIndexEntry> applyDbTextsToSearchEntries(
  List<SearchIndexEntry> entries,
  DbLocationContent? Function(String locationId) dbOf,
) {
  final result = <SearchIndexEntry>[];

  for (final entry in entries) {
    if (entry.kind != SearchEntryKind.poi) {
      result.add(entry);
      continue;
    }

    final db = dbOf(entry.locationId);
    if (db == null || db.isEmpty) continue;

    final title = db.titleOf(entry.id)?.trim();
    if (title == null || title.isEmpty) continue;

    result.add(
      entry.copyWith(
        title: title,
        desc: searchDescFromDb(
          sentences: db.sentencesOf(entry.id),
          article: db.articleOf(entry.id),
          excluded: db.exclusionsOf(entry.id).toSet(),
        ),
      ),
    );
  }

  return result;
}