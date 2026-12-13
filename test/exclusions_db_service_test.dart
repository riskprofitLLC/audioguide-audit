/// Тесты клиента БД исключений предложений (ProxyExclusionsDbService)
/// на мок-транспорте http: чтение списка, PUT/DELETE, 404 на DELETE,
/// битый JSON. Настоящая сеть не используется.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:island_guide/features/admin/services/exclusions_db_service.dart';

const _url = 'http://proxy.test/api';

/// Мок прокси: пароль → токен, журнал запросов в [log].
http.Client _mockProxy({
  List<String>? log,
  int exclusionsStatus = 200,
  String exclusionsBody = '{"exclusions":[]}',
  int putStatus = 200,
  int deleteStatus = 200,
  int clearStatus = 200,
}) {
  return MockClient((request) async {
    final path = request.url.path;
    log?.add('${request.method} ${request.url} ${request.body}');

    http.Response json(Object? payload, int status) => http.Response.bytes(
          utf8.encode(jsonEncode(payload)),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

    if (path.endsWith('/session')) {
      return json({'token': 'tok-1'}, 200);
    }

    if (path.endsWith('/stress/exclusions/poi')) {
      return json({'ok': true}, clearStatus);
    }

    if (path.endsWith('/stress/exclusions')) {
      switch (request.method) {
        case 'GET':
          return http.Response.bytes(
            utf8.encode(exclusionsBody),
            exclusionsStatus,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case 'PUT':
          return json({'ok': true}, putStatus);
        case 'DELETE':
          return json({'ok': true}, deleteStatus);
      }
    }

    return json({'error': 'неизвестный endpoint'}, 404);
  });
}

ProxyExclusionsDbService _service(http.Client client) =>
    ProxyExclusionsDbService(proxyUrl: _url, password: 'pw', client: client);

void main() {
  group('fetchExclusions', () {
    test('возвращает номера только запрошенной точки', () async {
      final client = _mockProxy(
        exclusionsBody: jsonEncode({
          'exclusions': [
            {'island': 'gemiler', 'poi': 'poi-01', 'sentence': 2, 'lang': 'tr-TR'},
            {'island': 'gemiler', 'poi': 'poi-01', 'sentence': 5, 'lang': 'tr-TR'},
            {'island': 'gemiler', 'poi': 'poi-02', 'sentence': 7, 'lang': 'tr-TR'},
            {'island': 'kekova', 'poi': 'poi-01', 'sentence': 9, 'lang': 'tr-TR'},
          ],
        }),
      );

      final result = await _service(client).fetchExclusions('gemiler', 'poi-01');

      expect(result, {2, 5});
    });

    test('404 трактуется как пустой список', () async {
      final client = _mockProxy(exclusionsStatus: 404);

      expect(await _service(client).fetchExclusions('gemiler', 'poi-01'),
          isEmpty);
    });

    test('битый JSON — пустое множество, без исключения', () async {
      final client = _mockProxy(exclusionsBody: 'не json{{{');

      expect(await _service(client).fetchExclusions('gemiler', 'poi-01'),
          isEmpty);
    });

    test('номера < 1 и нечисловые отбрасываются', () async {
      final client = _mockProxy(
        exclusionsBody: jsonEncode({
          'exclusions': [
            {'island': 'gemiler', 'poi': 'poi-01', 'sentence': 0},
            {'island': 'gemiler', 'poi': 'poi-01', 'sentence': -3},
            {'island': 'gemiler', 'poi': 'poi-01', 'sentence': 'abc'},
            {'island': 'gemiler', 'poi': 'poi-01', 'sentence': 4},
          ],
        }),
      );

      expect(await _service(client).fetchExclusions('gemiler', 'poi-01'),
          {4});
    });
  });

  group('addExclusion / removeExclusion', () {
    test('PUT шлёт island/poi/sentence/lang в теле', () async {
      final log = <String>[];
      final client = _mockProxy(log: log);

      await _service(client).addExclusion('gemiler', 'poi-01', 3);

      final put = log.firstWhere((l) => l.startsWith('PUT'));
      expect(put, contains('/stress/exclusions'));
      expect(put, contains('"island":"gemiler"'));
      expect(put, contains('"poi":"poi-01"'));
      expect(put, contains('"sentence":3'));
      expect(put, contains('"lang":"tr-TR"'));
    });

    test('DELETE шлёт query-параметры', () async {
      final log = <String>[];
      final client = _mockProxy(log: log);

      await _service(client).removeExclusion('gemiler', 'poi-01', 3);

      final delete = log.firstWhere((l) => l.startsWith('DELETE'));
      expect(delete, contains('island=gemiler'));
      expect(delete, contains('poi=poi-01'));
      expect(delete, contains('sentence=3'));
      expect(delete, contains('lang=tr-TR'));
    });

    test('404 на DELETE — успех (исключения уже нет)', () async {
      final client = _mockProxy(deleteStatus: 404);

      await expectLater(
        _service(client).removeExclusion('gemiler', 'poi-01', 3),
        completes,
      );
    });

    test('500 на DELETE — исключение', () async {
      final client = _mockProxy(deleteStatus: 500);

      await expectLater(
        _service(client).removeExclusion('gemiler', 'poi-01', 3),
        throwsA(anything),
      );
    });
  });

  group('clearPoiExclusions', () {
    test('DELETE на /stress/exclusions/poi с параметрами точки', () async {
      final log = <String>[];
      final client = _mockProxy(log: log);

      await _service(client).clearPoiExclusions('gemiler', 'poi-01');

      final delete = log.firstWhere((l) => l.startsWith('DELETE'));
      expect(delete, contains('/stress/exclusions/poi'));
      expect(delete, contains('island=gemiler'));
      expect(delete, contains('poi=poi-01'));
    });
  });

  group('parseExclusionsJson', () {
    test('битый JSON → пустое множество', () {
      expect(parseExclusionsJson('не json'), isEmpty);
      expect(parseExclusionsJson('{"exclusions": "не список"}'), isEmpty);
    });

    test('строковые номера принимаются, дробные и < 1 — нет', () {
      final parsed = parseExclusionsJson(jsonEncode({
        'exclusions': [
          {'sentence': '7'},
          {'sentence': 2.9},
          {'sentence': 0},
          {'sentence': 3},
        ],
      }));

      expect(parsed, {7, 3});
    });
  });
}
