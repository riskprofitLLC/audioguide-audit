/// Клиент БД ударений на сервере Frankfurt (ЭТАП 5 брифа
/// tmp/brief-stress-db.md): БД — единый источник правды для выделений
/// обоих цветов (красные `==**X**==`, синие `++**X**++`).
///
/// API — через тот же серверный прокси, что и правки контента
/// (база `https://ednar.duckdns.org/audioguide/admin/api`):
/// - `POST /session {"password": …}` → `{token}` (сеанс, как у
///   [ProxyAdminService]);
/// - `GET /stress/words?poi=<island>/<poi>` → слова с places этой точки
///   обоих цветов: `{"words":[{"word":…,"places":[{"island":…,"poi":…,
///   "sentence":…,"color":"red"|"blue","letter":…}]}]}`;
/// - `PUT /stress/word {word, place:{island, poi, sentence, color, letter?}}`
///   → upsert (идемпотентно);
/// - `DELETE /stress/place?word=..&island=..&poi=..&sentence=..&color=..`
///   → удаление одного place.
///
/// Без прокси (`ADMIN_PROXY_URL` пуст — локальный GitHub-режим) сервис
/// недоступен ([UnavailableStressDbService]): редактор работает по
/// прежним инлайн-маркерам.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'admin_lang.dart' show kAdminFallbackLang;
import 'admin_user_exception.dart';
import 'admin_http.dart';
import 'content_db_service.dart' show kContentLangs;
import 'rich_text_model.dart' show StressColor;

/// Одно место ударения в БД: слово + точка + номер предложения + цвет.
class StressPlace {

  const StressPlace({
    required this.word,
    required this.island,
    required this.poi,
    required this.sentence,
    required this.color,
    this.letter,
    this.lang = kAdminFallbackLang,
  });

  /// Слово целиком (БД хранит слово, а не позицию в тексте).
  final String word;

  final String island;

  final String poi;

  /// Сквозной номер предложения — как у файлов озвучки `001.mp3`.
  final int sentence;

  final StressColor color;

  /// Ударная буква внутри слова (null — выделено всё слово).
  final String? letter;

  /// Язык записи: панель выделенных слов и сохранение работают в
  /// разрезе выбранного языка приложения (решение владельца:
  /// «БД — источник», ударения RU и EN не смешиваются).
  final String lang;

  /// Имя цвета в API БД.
  String get colorName => color == StressColor.blue ? 'blue' : 'red';

  /// Ключ дедупа/сравнения: (точка, слово, предложение, цвет).
  String get key => '$island/$poi#$word#$sentence#$colorName';

  @override
  bool operator ==(Object other) =>
      other is StressPlace &&
      other.key == key &&
      other.letter == letter &&
      other.lang == lang;

  @override
  int get hashCode => Object.hash(key, letter, lang);

  @override
  String toString() => 'StressPlace($key, letter: $letter)';
}

/// Сервис БД ударений.
abstract class StressDbService {
  /// Закрывает HTTP-клиент (если есть). По умолчанию — no-op.
  void close() {}


  /// Доступна ли БД (прокси настроен). Нет — редактор на инлайн-маркерах.
  bool get isAvailable;

  /// Places точки `island/poi` обоих цветов для языка [lang].
Future<List<StressPlace>> fetchPlaces(
String island ,
String poi ,
String lang ,
);

/// Upsert одного place (идемпотентно).
Future<void> upsertPlace(StressPlace place );

/// Удаление одного place.
Future<void> deletePlace(StressPlace place );

/// Удаление ВСЕХ мест ударений точки во всех языках (CRUD админки:
/// удалённая точка не оставляет строк в stress_places).
Future<void> deletePoiPlaces(String island ,String poi );
}

/// БД недоступна (нет `ADMIN_PROXY_URL`): чтение — пусто, запись — ошибка.
class UnavailableStressDbService implements StressDbService {
  @override
  void close() {}


  const UnavailableStressDbService();

  @override
  bool get isAvailable => false;

  @override
  Future<List<StressPlace>> fetchPlaces(
    String island,
    String poi,
    String lang,
  ) async =>
      const [];

  @override
  Future<void> upsertPlace(StressPlace place) async {
    throw const AdminUserException(AdminErrorCode.stressDbUnavailable);
  }

  @override
  Future<void> deletePlace(StressPlace place) async {
    throw const AdminUserException(AdminErrorCode.stressDbUnavailable);
  }

  @override
  Future<void> deletePoiPlaces(String island, String poi) async {
    throw const AdminUserException(AdminErrorCode.stressDbUnavailable);
  }
}

/// Клиент БД ударений через серверный прокси (сеанс — как у
/// [ProxyAdminService]: пароль обменивается на токен один раз).
class ProxyStressDbService implements StressDbService {

  ProxyStressDbService({
    required this.proxyUrl,
    String? password,
    http.Client? client,
  })  : _client = client ?? http.Client(),
        password = password ?? '';

  /// Базовый URL прокси, например `https://ednar.duckdns.org/audioguide/admin/api`.
  final String proxyUrl;

  /// Пароль обмена на сессионный токен.
  final String password;

  final http.Client _client;

  static const _timeout = Duration(seconds: 30);

  @override
  bool get isAvailable => true;

  @override
  Future<List<StressPlace>> fetchPlaces(
    String island,
    String poi,
    String lang,
  ) async {
    final token = await _session();

    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final uri = Uri.parse('$proxyUrl/stress/words').replace(
      queryParameters: {'poi': '$island/$poi', 'lang': lang},
    );

    final res = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(_timeout);

    // Точки без выделений сервер может отдать 404 — это пустой список.
    if (res.statusCode == 404) return const [];

    if (res.statusCode != 200) {
      throw AdminUserException(AdminErrorCode.stressDbStatus, params: {'status': '${res.statusCode} ${res.body}'});
    }

    return parseStressWordsJson(
      res.body,
      island: island,
      poi: poi,
      lang: lang,
    );
  }

  @override
  Future<void> upsertPlace(StressPlace place) async {
    final token = await _session();

    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final res = await _client
        .put(
          Uri.parse('$proxyUrl/stress/word'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json; charset=utf-8',
          },
          body: jsonEncode({
            'word': place.word,
            'lang': place.lang,
            'place': {
              'island': place.island,
              'poi': place.poi,
              'sentence': place.sentence,
              'color': place.colorName,
              if (place.letter != null) 'letter': place.letter,
            },
          }),
        )
        .timeout(_timeout);

    if (res.statusCode != 200 && res.statusCode != 201) {
      throw AdminUserException(AdminErrorCode.stressDbStatus,
          params: {'status': 'PUT ${res.statusCode} ${res.body}'});
    }
  }

  @override
  Future<void> deletePlace(StressPlace place) async {
    final token = await _session();

    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final uri = Uri.parse('$proxyUrl/stress/place').replace(
      queryParameters: {
        'word': place.word,
        'lang': place.lang,
        'island': place.island,
        'poi': place.poi,
        'sentence': '${place.sentence}',
        'color': place.colorName,
      },
    );

    final res = await _client
        .delete(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(_timeout);

    // 404 — place уже нет в БД, цель достигнута.
    if (res.statusCode == 404) return;

    if (res.statusCode != 200) {
      throw AdminUserException(AdminErrorCode.stressDbStatus,
          params: {'status': 'DELETE ${res.statusCode} ${res.body}'});
    }
  }

  @override
  Future<void> deletePoiPlaces(String island, String poi) async {
    // Языки перебираем явно: выделения RU и EN живут раздельно.
    for (final lang in kContentLangs) {
      final places = await fetchPlaces(island, poi, lang);

      for (final place in places) {
        await deletePlace(place);
      }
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

/// Разбор ответа `GET /stress/words?poi=…`:
/// `{"words":[{"word":…,"places":[{island,poi,sentence,color,letter}]}]}`.
///
/// Терпим и плоскую форму (элементы — сами place со своим `word`), чтобы
/// клиент не падал на варианте сервера. При заданных [island]/[poi] чужие
/// places отфильтровываются.
List<StressPlace> parseStressWordsJson(
  String body, {
  String? island,
  String? poi,
  String? lang,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    // Не-JSON ответ — пустой список, а не исключение.
    return const [];
  }

  final List<Object?> items;

  if (decoded is Map<String, Object?>) {
    final words = decoded['words'] ?? decoded['places'];
    items = words is List ? words : const [];
  } else if (decoded is List<Object?>) {
    items = decoded;
  } else {
    items = const [];
  }

  final out = <StressPlace>[];

  for (final item in items) {
    if (item is! Map<String, Object?>) continue;

    final word = item['word'];

    if (word is! String || word.isEmpty) continue;

    final places = item['places'];

    if (places is List) {
      for (final p in places) {
        if (p is Map<String, Object?>) {
          final place = _placeFromJson(word, p);

          if (place != null) out.add(place);
        }
      }
    } else if (item['sentence'] != null) {
      // Плоский элемент — сам place.
      final place = _placeFromJson(word, item);

      if (place != null) out.add(place);
    }
  }

  if (island != null && poi != null) {
    return [
      for (final p in out)
        if (p.island == island && p.poi == poi) p,
    ];
  }

  return out;
}

StressPlace? _placeFromJson(String word, Map<String, Object?> json) {
  final sentence = json['sentence'];
  final island = json['island'];
  final poi = json['poi'];

  if (sentence is! int || island is! String || poi is! String) return null;

  final letter = json['letter'];

  final lang = json['lang'] as String?;

  return StressPlace(
    word: word,
    island: island,
    poi: poi,
    sentence: sentence,
    color: stressColorFromName(json['color'] as String?),
    letter: letter is String && letter.isNotEmpty ? letter : null,
    lang: lang != null && lang.isNotEmpty ? lang : kAdminFallbackLang,
  );
}

/// Цвет из имени в API БД (неизвестное/отсутствующее — красный,
/// обратная совместимость со старыми записями).
StressColor stressColorFromName(String? name) =>
    name == 'blue' ? StressColor.blue : StressColor.red;
