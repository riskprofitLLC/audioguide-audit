/// Общие помощники для HTTP-клиентов админки: безопасный разбор
/// JSON (не-JSON ответ не роняет каст) и сессия прокси с защитой
/// от параллельных запросов токена.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

/// Разбирает тело как JSON-объект; не-JSON или не-объект → null.
Map<String, Object?>? tryDecodeJsonObject(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, Object?>) return decoded;
    if (decoded is Map) return Map<String, Object?>.from(decoded);
    return null;
  } catch (_) {
    return null;
  }
}

/// Разбирает тело как JSON-список; не-JSON или не-список → null.
List<Object?>? tryDecodeJsonList(String body) {
  try {
    final decoded = jsonDecode(body);
    return decoded is List ? decoded : null;
  } catch (_) {
    return null;
  }
}

/// Сессия прокси: пароль обменивается на токен один раз.
///
/// Параллельные вызовы [token] делят один запрос — иначе пачка
/// одновременных запросов без токена слала бы по POST /session каждый.
class ProxySession {
  ProxySession({
    required this.proxyUrl,
    required this.password,
    required this.client,
    this.timeout = const Duration(seconds: 30),
  });

  final String proxyUrl;
  final String password;
  final http.Client client;
  final Duration timeout;

  String? _token;
  Future<String?>? _inFlight;

  /// Токен сессии или null (пароль не подошёл / прокси недоступен).
  Future<String?> token() {
    final cached = _token;
    if (cached != null) return Future.value(cached);
    return _inFlight ??= _fetch().whenComplete(() => _inFlight = null);
  }

  Future<String?> _fetch() async {
    // Сетевые ошибки и таймаут пробрасываются вызывающему — как и до
    // выделения ProxySession (вызывающие их не ловят).
    final res = await client
        .post(
          Uri.parse('$proxyUrl/session'),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode({'password': password}),
        )
        .timeout(timeout);

    if (res.statusCode != 200) return null;

    final token = tryDecodeJsonObject(res.body)?['token'];
    if (token is String && token.isNotEmpty) {
      _token = token;
      return token;
    }
    return null;
  }
}
