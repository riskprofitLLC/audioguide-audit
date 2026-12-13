// Фейки БД для тестов CRUD админки (AdminContentOps): запоминают,
// какие строки созданы и удалены — без сети и прокси.

import 'package:island_guide/features/admin/services/content_db_service.dart';
import 'package:island_guide/features/admin/services/stress_db_service.dart';
import 'package:island_guide/features/admin/services/rich_text_model.dart'
    show StressColor;

/// Фейк контента БД: статьи и предложения точки.
class FakeCrudContentDb implements ContentDbService {
  @override
  void close() {}

  FakeCrudContentDb({this.available = true});

  final bool available;

  /// Созданные статьи: `<остров>/<точка>/<язык>` → (название, текст).
  final Map<String, ({String? title, String? text})> articles = {};

  /// Созданные предложения по ключу `<остров>/<точка>`.
  final Map<String, List<SentenceContentRow>> sentences = {};

  /// Все вызовы putSentences (в том числе пустые): факт записи важен
  /// сам по себе — у новой точки строк в sentence_content ещё нет.
  final List<List<SentenceContentRow>> putSentenceCalls = [];

  /// Удалённый контент точек.
  final List<String> deleted = [];

  @override
  bool get isAvailable => available;

  @override
  Future<DbArticle> fetchArticle(String islandId, String poiId, String lang) async {
    final row = articles['$islandId/$poiId/$lang'];

    return DbArticle(title: row?.title, text: row?.text);
  }

  @override
  Future<void> putArticle(
    String islandId,
    String poiId,
    String lang, {
    String? title,
    String? text,
  }) async {
    articles['$islandId/$poiId/$lang'] = (title: title, text: text);
  }

  @override
  Future<List<SentenceContentRow>> fetchSentences(
    String islandId,
    String poiId,
    String lang,
  ) async =>
      sentences['$islandId/$poiId'] ?? const [];

  @override
  Future<void> putSentences(List<SentenceContentRow> rows) async {
    putSentenceCalls.add(rows);

    if (rows.isEmpty) return;

    final key = '${rows.first.island}/${rows.first.poi}';

    sentences[key] = rows;
  }

  @override
  Future<void> deletePoiContent(String islandId, String poiId) async {
    deleted.add('$islandId/$poiId');

    articles.removeWhere((key, _) => key.startsWith('$islandId/$poiId/'));

    sentences.remove('$islandId/$poiId');
  }
}

/// Фейк БД ударений: места точки.
class FakeCrudStressDb implements StressDbService {
  FakeCrudStressDb({this.available = true});

  @override
  void close() {}

  final bool available;

  /// Места по ключу `<остров>/<точка>`.
  final Map<String, List<StressPlace>> places = {};

  /// Удалённые места.
  final List<StressPlace> deletedPlaces = [];

  @override
  bool get isAvailable => available;

  @override
  Future<List<StressPlace>> fetchPlaces(
    String island,
    String poi,
    String lang,
  ) async =>
      places['$island/$poi']?.where((p) => p.lang == lang).toList() ?? const [];

  @override
  Future<void> upsertPlace(StressPlace place) async {
    final key = '${place.island}/${place.poi}';

    places.putIfAbsent(key, () => []).add(place);
  }

  @override
  Future<void> deletePlace(StressPlace place) async {
    deletedPlaces.add(place);

    places['${place.island}/${place.poi}']
        ?.removeWhere((p) => p.key == place.key && p.lang == place.lang);
  }

  @override
Future<void> deletePoiPlaces(String island ,String poi ) async {
for (final lang in const ['ru-RU' ,'en-US']) {
for (final place in await fetchPlaces(island ,poi ,lang)) {
await deletePlace(place);
}
}
}
}

/// Место ударения для тестов.
StressPlace place(
String island ,
String poi ,
String word , {
int sentence = 1 ,
StressColor color = StressColor.red ,
String lang = 'ru-RU',
}) =>
StressPlace(
word: word ,
island: island ,
poi: poi ,
sentence: sentence ,
color: color ,
lang: lang ,
);