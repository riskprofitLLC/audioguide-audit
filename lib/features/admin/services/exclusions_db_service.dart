/// Клиент БД исключений предложений из языка (tr-TR).
///
/// Таблица `sentence_exclusions` на Frankfurt: предложения, которые
/// не должны попадать в турецкий контент (текст, аудио, пак).
/// API — через тот же серверный прокси, что и ударения:
/// - `GET /stress/exclusions?island=&poi=&lang=` → `{exclusions: [...]}`;
/// - `PUT /stress/exclusions {island, poi, sentence, lang}`;
/// - `DELETE /stress/exclusions?island=&poi=&sentence=&lang=`;
/// - `DELETE /stress/exclusions/poi?island=&poi=&lang=`.
///
/// Без `ADMIN_PROXY_URL` сервис недоступен ([UnavailableExclusionsDbService]).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'admin_http.dart';
import 'admin_user_exception.dart';

/// Язык исключений по умолчанию (решение владельца: турецкий).
const kExclusionsLang = 'tr-TR';

/// Сервис исключений предложений из языка.
abstract class ExclusionsDbService {
  /// Закрывает HTTP-клиент (если есть). По умолчанию — no-op.
  void close() {}

  /// Доступна ли БД (прокси настроен).
  bool get isAvailable;

  /// Номера исключённых предложений точки (1-based).
  Future<Set<int>> fetchExclusions(String island, String poi,
      {String lang = kExclusionsLang});

  /// Добавить исключение (идемпотентно).
  Future<void> addExclusion(String island, String poi, int sentence,
      {String lang = kExclusionsLang});

  /// Снять исключение.
  Future<void> removeExclusion(String island, String poi, int sentence,
      {String lang = kExclusionsLang});

  /// Снять все исключения точки.
  Future<void> clearPoiExclusions(String island, String poi,
      {String lang = kExclusionsLang});
}

/// БД недоступна (нет `ADMIN_PROXY_URL`): чтение — пусто, запись — ошибка.
class UnavailableExclusionsDbService implements ExclusionsDbService {
  const UnavailableExclusionsDbService();

  @override
  void close() {}

  @override
  bool get isAvailable => false;

  @override
  Future<Set<int>> fetchExclusions(String island, String poi,
          {String lang = kExclusionsLang}) async =>
      const {};

  @override
  Future<void> addExclusion(String island, String poi, int sentence,
      {String lang = kExclusionsLang}) async {
    throw const AdminUserException(AdminErrorCode.stressDbUnavailable);
  }

  @override
  Future<void> removeExclusion(String island, String poi, int sentence,
      {String lang = kExclusionsLang}) async {
    throw const AdminUserException(AdminErrorCode.stressDbUnavailable);
  }

  @override
  Future<void> clearPoiExclusions(String island, String poi,
      {String lang = kExclusionsLang}) async {
    throw const AdminUserException(AdminErrorCode.stressDbUnavailable);
  }
}

/// Клиент исключений через серверный прокси (сеанс — как у
/// [ProxyStressDbService]: пароль обменивается на токен один раз).
class ProxyExclusionsDbService implements ExclusionsDbService {
  ProxyExclusionsDbService({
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
  Future<Set<int>> fetchExclusions(String island, String poi,
      {String lang = kExclusionsLang}) async {
    final token = await _session();
    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final uri = Uri.parse('$proxyUrl/stress/exclusions').replace(
      queryParameters: {'island': island, 'poi': poi, 'lang': lang},
    );

    final res = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(_timeout);

    if (res.statusCode == 404) return const {};

    if (res.statusCode != 200) {
      throw AdminUserException(AdminErrorCode.stressDbStatus,
          params: {'status': '${res.statusCode} ${res.body}'});
    }

    return parseExclusionsJson(res.body, island: island, poi: poi);
  }

  @override
  Future<void> addExclusion(String island, String poi, int sentence,
      {String lang = kExclusionsLang}) async {
    final token = await _session();
    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final res = await _client
        .put(
          Uri.parse('$proxyUrl/stress/exclusions'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json; charset=utf-8',
          },
          body: jsonEncode({
            'island': island,
            'poi': poi,
            'sentence': sentence,
            'lang': lang,
          }),
        )
        .timeout(_timeout);

    if (res.statusCode != 200 && res.statusCode != 201) {
      throw AdminUserException(AdminErrorCode.stressDbStatus,
          params: {'status': 'PUT ${res.statusCode} ${res.body}'});
    }
  }

  @override
  Future<void> removeExclusion(String island, String poi, int sentence,
      {String lang = kExclusionsLang}) async {
    final token = await _session();
    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final uri = Uri.parse('$proxyUrl/stress/exclusions').replace(
      queryParameters: {
        'island': island,
        'poi': poi,
        'sentence': '$sentence',
        'lang': lang,
      },
    );

    final res = await _client
        .delete(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(_timeout);

    // 404 — исключения уже нет, цель достигнута.
    if (res.statusCode == 404) return;

    if (res.statusCode != 200) {
      throw AdminUserException(AdminErrorCode.stressDbStatus,
          params: {'status': 'DELETE ${res.statusCode} ${res.body}'});
    }
  }

  @override
  Future<void> clearPoiExclusions(String island, String poi,
      {String lang = kExclusionsLang}) async {
    final token = await _session();
    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final uri = Uri.parse('$proxyUrl/stress/exclusions/poi').replace(
      queryParameters: {'island': island, 'poi': poi, 'lang': lang},
    );

    final res = await _client
        .delete(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw AdminUserException(AdminErrorCode.stressDbStatus,
          params: {'status': 'DELETE ${res.statusCode} ${res.body}'});
    }
  }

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

/// Разбор ответа `GET /stress/exclusions`:
/// `{"exclusions":[{island,poi,sentence,lang}, ...]}`.
/// Чужие строки (другая точка) отфильтровываются.
Set<int> parseExclusionsJson(String body, {String? island, String? poi}) {
  final decoded = tryDecodeJsonObject(body);
  final list = decoded?['exclusions'];
  if (list is! List) return const {};

  final out = <int>{};
  for (final item in list) {
    if (item is! Map) continue;
    if (island != null && item['island'] != island) continue;
    if (poi != null && item['poi'] != poi) continue;
    final n = item['sentence'];
    final sentence = n is int ? n : int.tryParse('$n');
    if (sentence != null && sentence >= 1) out.add(sentence);
  }
  return out;
}
