// TASK E4: аналитика выключена без --dart-define=ANALYTICS_URL;
// с подменённым endpoint/клиентом события уходят батчем.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:island_guide/core/services/analytics.dart';

void main() {
  // Глобальные статики сбрасываем через addTearDown в каждом тесте —
  // даже при падении теста состояние не утекает в соседние.
  void resetAnalytics() {
    Analytics.debugEndpoint = null;
    Analytics.debugClient = null;
  }

  test('без ANALYTICS_URL аналитика выключена и не падает', () async {
    addTearDown(resetAnalytics);
    expect(Analytics.enabled, isFalse);
    Analytics.track('app_open');
    await Analytics.flush();
  });

  test('с endpoint события уходят одним POST с батчем', () async {
    addTearDown(resetAnalytics);
    final requests = <http.Request>[];
    Analytics.debugEndpoint = 'https://analytics.test/collect';
    Analytics.debugClient = MockClient((request) async {
      requests.add(request);
      return http.Response('{"ok":true}', 200);
    });

    expect(Analytics.enabled, isTrue);
    Analytics.track('app_open');
    Analytics.track('poi_open', {'poi': 'poi-01', 'island': 'gemiler'});
    await Analytics.flush();

    expect(requests, hasLength(1));
    final body = jsonDecode(requests.single.body) as Map<String, Object?>;
    final events = body['events'] as List<dynamic>;
    expect(events, hasLength(2));
    expect((events[0] as Map)['e'], 'app_open');
    expect((events[1] as Map)['e'], 'poi_open');
    expect(((events[1] as Map)['p'] as Map)['poi'], 'poi-01');
    // Сессионный id — 16 hex-символов, без PII.
    expect((events[0] as Map)['s'], matches(RegExp(r'^[0-9a-f]{16}$')));
  });

  test('ошибка сети глотается, события возвращаются в очередь', () async {
    addTearDown(resetAnalytics);
    Analytics.debugEndpoint = 'https://analytics.test/collect';
    Analytics.debugClient = MockClient((request) async {
      throw Exception('нет сети');
    });

    Analytics.track('app_open');
    await Analytics.flush(); // не бросает
    // Событие не потеряно: следующий flush с рабочим клиентом его отправит.
    var calls = 0;
    Analytics.debugClient = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    await Analytics.flush();
    expect(calls, 1);
  });
}
