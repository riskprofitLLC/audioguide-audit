// V1 audit-code2: тесты не должны ходить в продовую БД.
//
// Прогон `flutter test` шёл в боевые адреса контента, паков и
// audio-store (161 запрос из 47 файлов): результат зависел от сети и от
// того, что прод отвечает. Дефолты сетевых баз под тестом обязаны быть
// локальными — страже виден каждый резолвер приложения.

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/core/services/test_run_env.dart';
import 'package:island_guide/features/audio/services/audio_url.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';

/// Хост боевого сервера: ни один дефолт под тестом на него не ведёт.
const _prodHost = 'ednar.duckdns.org';

void main() {
  setUp(() {
    // Страж осмыслен только в тестовом прогоне: вне его дефолты боевые.
    expect(runningUnderFlutterTest, isTrue);
  });

  test('дефолт базового URL контента в тестах не ведёт на прод', () {
    final base = defaultDbContentBaseUrl();

    expect(base, isEmpty);
    expect(base, isNot(contains(_prodHost)));
  });

  test('URI локации из дефолта не резолвится в боевой хост', () {
    final service = DbContentService();
    final uri = service.locationUri('gemiler', 'ru-RU');

    expect(uri.host, isEmpty);
    expect(uri.path, '/location/gemiler');
    expect(uri.queryParameters['lang'], 'ru-RU');
  });

  test('дефолт audio-store в тестах не ведёт на прод', () {
    expect(dbAudioStoreBaseUrl(), isEmpty);
    expect(dbAudioStoreBaseUrl(), isNot(contains(_prodHost)));
  });

  test('URL файла предложения из дефолта не резолвится в боевой хост', () {
    final url = dbAudioUrl('tr-TR/fethiye/gemiler/way/poi-01/001.mp3');
    expect(dbAudioUrl('de-DE/fethiye/gemiler/way/poi-01/001.mp3'), contains('de-DE/'));

    expect(url, isNot(contains(_prodHost)));
  });

  test('дефолт базы языковых паков в тестах не ведёт на прод', () {
    final base = LangPackService.defaultLangPackBaseUrl();

    expect(base, isEmpty);
    expect(base, isNot(contains(_prodHost)));
  });

  test('дефолт базы резолва аудио пака в тестах без хоста', () {
    final base = defaultAudioBase();

    expect(base.host, isEmpty);
    expect(base.toString(), isNot(contains(_prodHost)));
  });

  test('ни один сетевой дефолт приложения не упоминает боевой хост', () {
    // Сводная проверка по всем резолверам сразу: новый дефолт с боевым
    // адресом роняет страж, даже если отдельный случай ещё не написан.
    final defaults = <String>[
      defaultDbContentBaseUrl(),
      dbAudioStoreBaseUrl(),
      LangPackService.defaultLangPackBaseUrl(),
      defaultAudioBase().toString(),
    ];

    for (final value in defaults) {
      expect(value, isNot(contains(_prodHost)), reason: 'дефолт ведёт на прод: $value');
    }
  });
}