// fetchSentenceMethods прокси-админки: успех, ошибка авторизации,
// не-200 — в proxy_admin_service_test этих веток нет.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:island_guide/features/admin/services/admin_user_exception.dart';
import 'package:island_guide/features/admin/services/proxy_admin_service.dart';

const _url = 'https://proxy.test/admin/api';

http.Client _mock({
  int sessionStatus = 200,
  int methodsStatus = 200,
  Object methodsBody = const [
    {'island': 'fethiye', 'poi': 'gemiler/poi-01', 'sentence': 3, 'voice': 'edge'},
  ],
}) {
  return MockClient((request) async {
    http.Response json(Object? payload, int status) => http.Response.bytes(
          utf8.encode(jsonEncode(payload)),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
    if (request.url.path.endsWith('/session')) {
      if (sessionStatus != 200) return json({'error': 'no'}, sessionStatus);
      return json({'token': 'tok'}, 200);
    }
    if (request.url.path.endsWith('/stress/sentences')) {
      if (methodsStatus != 200) return json({'error': 'db down'}, methodsStatus);
      return json(methodsBody, 200);
    }
    return json({'error': 'unknown'}, 404);
  });
}

void main() {
  test('успех: список методов распарсен', () async {
    final service = ProxyAdminService(proxyUrl: _url, client: _mock());
    final methods = await service.fetchSentenceMethods();
    expect(methods, hasLength(1));
    expect(methods.single.island, 'fethiye');
    expect(methods.single.sentence, 3);
    expect(methods.single.voice, 'edge');
    expect(methods.single.fileName, '003.mp3');
  });

  test('сессия не создалась (неверный пароль) — AdminUserException(proxyAuth)', () async {
    final service = ProxyAdminService(
      proxyUrl: _url,
      client: _mock(sessionStatus: 401),
    );
    expect(
      () => service.fetchSentenceMethods(),
      throwsA(predicate((e) => e is AdminUserException && e.code == AdminErrorCode.proxyAuth)),
    );
  });

  test('прокси ответил не-200 — AdminUserException(proxyStatus) со статусом', () async {
    final service = ProxyAdminService(
      proxyUrl: _url,
      client: _mock(methodsStatus: 500),
    );
    expect(
      () => service.fetchSentenceMethods(),
      throwsA(predicate((e) =>
          e is AdminUserException &&
          e.code == AdminErrorCode.proxyStatus &&
          e.params['status'].toString().contains('500'))),
    );
  });

  test('битое тело (не список) — AdminUserException, а не сырой каст', () async {
    final service = ProxyAdminService(
      proxyUrl: _url,
      client: _mock(methodsBody: {'not': 'a list'}),
    );
    expect(
      () => service.fetchSentenceMethods(),
      throwsA(isA<AdminUserException>()),
    );
  });
}
