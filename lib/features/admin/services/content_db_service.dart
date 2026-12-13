/// Клиент БД контента для админки: статьи и предложения точек.
///
/// БД Frankfurt — единственный источник текстов (решение владельца
/// 30.11.2026). Раньше редактор читал markdown из ветки GitHub
/// `content-edits`; теперь статья и предложения живут в БД:
/// - `content_meta` (entity='poi', field='text'|'title') — полная
///   статья и название точки выбранного языка;
/// - `sentence_content` — предложения с путями аудио и длительностями.
///
/// API — через серверный прокси с сессией (пароль админки), как у
/// [ProxyStressDbService]. Без `ADMIN_PROXY_URL` сервис недоступен
/// ([UnavailableContentDbService]) — редактор падает на прежние
/// источники (ветка GitHub / бандл).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'admin_http.dart';
import 'admin_user_exception.dart';

/// Статья точки из БД одного языка.
class DbArticle {
  const DbArticle({this.title, this.text});

  final String? title;

  /// Полный markdown статьи (с H1 и блоком квиза).
  final String? text;

  bool get isEmpty => (title == null || title!.isEmpty) && (text == null || text!.isEmpty);
}

/// Строка `sentence_content` одного языка.
class SentenceContentRow {
  const SentenceContentRow({
    required this.island,
    required this.poi,
    required this.sentence,
    required this.lang,
    this.text,
    this.audioPath,
    this.voice,
    this.durationMs,
  });

  final String island;
  final String poi;
  final int sentence;
  final String lang;
  final String? text;

  /// Метки ударений (U+0301) в тексте не хранятся: генерируются из
  /// `stress_places` функцией `applyStress`.
  final String? audioPath;
  final String? voice;
  final int? durationMs;

  Map<String, Object?> toJson() => {
        'island': island,
        'poi': poi,
        'sentence': sentence,
        'lang': lang,
        if (text != null) 'text': text,

        if (audioPath != null) 'audio_path': audioPath,
        if (voice != null) 'voice': voice,
        if (durationMs != null) 'duration_ms': durationMs,
      };
}

/// Языки контента: ударения и статьи RU, EN и TR не смешиваются.
const kContentLangs = <String>['ru-RU', 'en-US', 'tr-TR', 'de-DE'];

/// Сервис контента БД для админки.
abstract class ContentDbService {
  bool get isAvailable;

  /// Закрывает HTTP-клиент (если есть). По умолчанию — no-op.
  void close() {}

Future<DbArticle> fetchArticle(String islandId ,String poiId ,String lang);

/// Удаление статьи и предложений точки ВО ВСЕХ языках (CRUD админки:
/// удалённая точка не оставляет сирот в content_meta/sentence_content).
Future<void> deletePoiContent(String islandId ,String poiId);

Future<void> putArticle(
String islandId ,
String poiId ,
String lang , {
String? title ,
String? text ,
});

Future<List<SentenceContentRow>> fetchSentences(
String islandId ,
String poiId ,
String lang ,
);

Future<void> putSentences(List<SentenceContentRow> rows );
}
/// БД недоступна (нет `ADMIN_PROXY_URL`): чтение — пусто, запись — ошибка.
class UnavailableContentDbService implements ContentDbService {
  const UnavailableContentDbService();

  @override
  bool get isAvailable => false;

  @override
  void close() {}

  @override
  Future<DbArticle> fetchArticle(String islandId, String poiId, String lang) async =>
      const DbArticle();

  @override
  Future<void> deletePoiContent(String islandId, String poiId) async {
    throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
  }

  @override
  Future<void> putArticle(
    String islandId,
    String poiId,
    String lang, {
    String? title,
    String? text,
  }) async {
    throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
  }

  @override
  Future<List<SentenceContentRow>> fetchSentences(
    String islandId,
    String poiId,
    String lang,
  ) async =>
      const [];

  @override
  Future<void> putSentences(List<SentenceContentRow> rows) async {
    throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
  }
}

/// Клиент контента БД через серверный прокси (сессия — как у
/// [ProxyStressDbService]: пароль обменивается на токен один раз).
class ProxyContentDbService implements ContentDbService {
  ProxyContentDbService({
    required this.proxyUrl,
    String? password,
    http.Client? client,
  })  : _client = client ?? http.Client(),
        password = password ?? '';

  final String proxyUrl;
  final String password;
  final http.Client _client;

  static const _timeout = Duration(seconds: 30);

  @override
  bool get isAvailable => true;

  @override
Future<DbArticle> fetchArticle(String islandId ,String poiId ,String lang) async {
final token = await _session();
if (token == null) {
throw const AdminUserException(AdminErrorCode.proxyAuth);
}
final uri = Uri.parse('$proxyUrl/stress/content-meta').replace(
queryParameters: {
'entity': 'poi',
'id': '$islandId/$poiId',
'lang': lang ,
},
);
final res = await _client
.get(uri, headers: {'Authorization': 'Bearer $token'})
.timeout(_timeout);

// Точки без статьи в БД сервер отдаёт пустым списком.
if (res.statusCode != 200) {
throw AdminUserException(AdminErrorCode.contentDbStatus ,
params: {'status': '${res.statusCode} ${res.body}'});
}

String? title;
String? text;
// Битый JSON — FormatException, как раньше (вызывающие его ждут);
// валидный JSON не-список — пустая статья.
final Object? decodedRaw;
try {
  decodedRaw = jsonDecode(res.body);
} on FormatException {
  rethrow;
}
final decoded = decodedRaw is List ? decodedRaw : null;
if (decoded != null) {
for (final raw in decoded) {
if (raw is! Map<String, Object?>) continue;
final field = raw['field'] as String?;
final value = raw['value'] as String?;
if (field == null || value == null || value.isEmpty) continue;
if (field == 'title') title = value;
if (field == 'text') text = value;
}
}
return DbArticle(title: title ,text: text );
}

@override
Future<void> putArticle(
String islandId ,
String poiId ,
String lang , {
String? title ,
String? text ,
}) async {
final token = await _session();
if (token == null) {
throw const AdminUserException(AdminErrorCode.proxyAuth);
}
final items = <Map<String, Object?>>[
if (title != null && title.isNotEmpty)
{
'entity': 'poi',
'id': '$islandId/$poiId',
'field': 'title',
'lang': lang ,
'value': title ,
},
if (text != null && text.isNotEmpty)
{
'entity': 'poi',
'id': '$islandId/$poiId',
'field': 'text',
'lang': lang ,
'value': text ,
},
];
if (items.isEmpty) return;

final res = await _client
.put(
      Uri.parse('$proxyUrl/stress/content-meta'),
headers: {
'Authorization': 'Bearer $token',
'Content-Type': 'application/json; charset=utf-8',
},
body: jsonEncode({'items': items}),
)
.timeout(_timeout);

if (res.statusCode != 200) {
throw AdminUserException(AdminErrorCode.contentDbStatus ,
params: {'status': 'PUT ${res.statusCode} ${res.body}'});
}
}

@override
Future<List<SentenceContentRow>> fetchSentences(
String islandId ,
String poiId ,
String lang ,
) async {
final token = await _session();
if (token == null) {
throw const AdminUserException(AdminErrorCode.proxyAuth);
}
final uri = Uri.parse('$proxyUrl/stress/sentence-content').replace(
queryParameters: {'island': islandId ,'poi': poiId ,'lang': lang },
);
final res = await _client
.get(uri, headers: {'Authorization': 'Bearer $token'})
.timeout(_timeout);

if (res.statusCode != 200) {
throw AdminUserException(AdminErrorCode.contentDbStatus ,
params: {'status': '${res.statusCode} ${res.body}'});
}

final Object? decodedRaw;
try {
  decodedRaw = jsonDecode(res.body);
} on FormatException {
  rethrow;
}
if (decodedRaw is! List) return const [];
final decoded = decodedRaw;
return [
for (final raw in decoded)
if (raw is Map<String, Object?>)
if (raw['text'] is String && raw['audio_path'] is String && raw['voice'] is String)
SentenceContentRow(
island: raw['island'] as String? ?? islandId ,
poi: raw['poi'] as String? ?? poiId ,
sentence: (raw['sentence'] as num?)?.toInt() ?? 0,
lang: raw['lang'] as String? ?? lang ,
text: raw['text'] as String ,
audioPath: raw['audio_path'] as String ,
voice: raw['voice'] as String ,
durationMs: (raw['duration_ms'] as num?)?.toInt(),
),
];
}

@override
Future<void> putSentences(List<SentenceContentRow> rows ) async {
if (rows.isEmpty) return;
final token = await _session();
if (token == null) {
throw const AdminUserException(AdminErrorCode.proxyAuth);
}
final res = await _client
.put(
Uri.parse('$proxyUrl/stress/sentence-content'),
headers: {
'Authorization': 'Bearer $token',
'Content-Type': 'application/json; charset=utf-8',
},
body: jsonEncode({
'items': [for (final r in rows ) r.toJson()],
}),
)
.timeout(_timeout);

if (res.statusCode != 200) {
throw AdminUserException(AdminErrorCode.contentDbStatus ,
params: {'status': 'PUT ${res.statusCode} ${res.body}'});
}
}

@override
Future<void> deletePoiContent(String islandId ,String poiId ) async {
final token = await _session();
if (token == null) {
throw const AdminUserException(AdminErrorCode.proxyAuth);
}
final headers = {'Authorization': 'Bearer $token'};
final meta = await _client
.delete(
Uri.parse('$proxyUrl/stress/content-meta').replace(
queryParameters: {'id': '$islandId/$poiId'},
),
headers: headers,
)
.timeout(_timeout);

// 404 — строк и не было: цель (сирот нет) достигнута.
if (meta.statusCode != 200 && meta.statusCode != 404) {
throw AdminUserException(AdminErrorCode.contentDbStatus ,
params: {'status': 'DELETE content-meta ${meta.statusCode} ${meta.body}'});
}

final sentences = await _client
.delete(
Uri.parse('$proxyUrl/stress/sentence-content').replace(
queryParameters: {'island': islandId ,'poi': poiId},
),
headers: headers,
)
.timeout(_timeout);

if (sentences.statusCode != 200 && sentences.statusCode != 404) {
throw AdminUserException(AdminErrorCode.contentDbStatus ,
params: {
'status': 'DELETE sentence-content ${sentences.statusCode} ${sentences.body}'
});
}
}

/// Сеанс прокси: пароль обменивается на токен один раз;
/// параллельные вызовы делят один запрос (ProxySession).
late final ProxySession _sessionHelper = ProxySession(
proxyUrl: proxyUrl,
password: password,
client: _client,
timeout: _timeout,
);

Future<String?> _session() => _sessionHelper.token();

@override
void close() => _client.close();
}
