// Фейк сервиса контента БД для тестов админки: статья и предложения
// уходят в content_meta/sentence_content, git-коммит остаётся только
// за очередью переименований манифестов.

import 'package:island_guide/features/admin/services/admin_user_exception.dart';
import 'package:island_guide/features/admin/services/content_db_service.dart';

/// Запоминает, что именно ушло в БД при сохранении.
class FakeContentDbService implements ContentDbService {
  @override
  void close() {}

  FakeContentDbService({
    DbArticle article = const DbArticle(),
    List<SentenceContentRow> sentences = const [],
    Map<String, DbArticle> articlesByPoi = const {},
    Map<String, DbArticle> articlesByLang = const {},
    Map<String, List<SentenceContentRow>> sentencesByLang = const {},
    Object? writeError,
  })  : _article = article,
        _sentences = sentences,
        _articlesByPoi = articlesByPoi,
        _articlesByLang = articlesByLang,
        _sentencesByLang = sentencesByLang,
        _writeError = writeError;

  final DbArticle _article;

  /// Статья конкретной точки (если задана) — иначе общая [article].
  final Map<String, DbArticle> _articlesByPoi;

  /// Статья конкретного языка (`ru-RU`/`en-US`) — приоритетнее общей.
  final Map<String, DbArticle> _articlesByLang;

  /// Предложения конкретного языка — приоритетнее общих.
  final Map<String, List<SentenceContentRow>> _sentencesByLang;

  final List<SentenceContentRow> _sentences;

  /// Ошибка записи: БД есть на чтение, но сохранение невозможно
  /// (например, прокси отвалился между загрузкой и сохранением).
  final Object? _writeError;

  /// Последняя сохранённая статья (null — не сохраняли).
  String? savedText;

  /// Последнее сохранённое название точки.
  String? savedTitle;

  /// Последние сохранённые предложения.
  List<SentenceContentRow> savedSentences = const [];

  /// Язык последнего сохранения.
  String? savedLang;

  /// Сохранённые названия точки по языкам.
  final Map<String, String> savedTitles = {};

  /// Удалённый контент точки (`<остров>/<точка>`), если удаляли.
  final List<String> deletedPois = [];

  /// БД упала между загрузкой и сохранением: запись обязана падать
  /// понятной ошибкой, а не молчаливым «Сохранено».
  bool down = false;
  /// Языки чтения статьи — проверка выбора языка.
  final List<String> requestedArticleLangs = <String>[];

  /// Языки чтения предложений.
  final List<String> requestedSentenceLangs = <String>[];

  @override
  bool get isAvailable => !down;

  @override
  Future<DbArticle> fetchArticle(
    String island,
    String poi,
    String lang,
  ) async {
    requestedArticleLangs.add(lang);
    return _articlesByLang[lang] ?? _articlesByPoi[poi] ?? _article;
  }

  @override
Future<void> putArticle(
String island ,
String poi ,
String lang , {
String? title ,
String? text ,
}) async {
if (down) {
throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
}
if (_writeError != null) {
throw _writeError;
}
savedText =
text ;
savedTitle =
title ;
savedLang =
lang ;
if (title != null) {
savedTitles[lang] =
title ;
}
}

@override
Future<List<SentenceContentRow>> fetchSentences(
String island ,
String poi ,
String lang ,
) async {
requestedSentenceLangs.add(lang);
return (_sentencesByLang[lang] ?? _sentences);
}

@override
Future<void> putSentences(List<SentenceContentRow> rows ) async {
if (down) {
throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
}
if (_writeError != null) {
throw _writeError;
}
savedSentences =
rows ;
}

@override
Future<void> deletePoiContent(String islandId ,String poiId ) async {
if (down) {
throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
}
deletedPois.add('$islandId/$poiId');
savedText =
null ;
savedSentences =
const [];
}
}