// N-F11/N6-F2 (аудиты #5/#6): возврат сети после упавшей скачки pack'а
// повторяет её автоматически. Общая функция — retryFailedPackDownload из
// language_pack_provider.dart: native зовёт её на AppLifecycleState.resumed
// (lib/app/app.dart), web — по браузерному событию `online`
// (languagePackWatcherProvider). Тест гоняет общую функцию напрямую.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/content/services/lang_pack_storage.dart';
import 'package:island_guide/features/settings/providers/language_pack_provider.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';
import 'package:island_guide/features/settings/services/app_settings.dart';

import 'support/test_database.dart';

const baseUrl = 'https://app.test/audioguide';
const packLocale = 'en-US';

class FakeHttpClient implements LangPackHttpClient {
  FakeHttpClient(this.routes);

  final Map<String, Uint8List> routes;
  int callCount = 0;

  @override
  Future<Uint8List> get(Uri url) async {
    callCount++;
    final bytes = routes[url.toString()];
    if (bytes == null) throw Exception('offline: нет маршрута для $url');
    return bytes;
  }
}

class FakeStorage implements LangPackStorage {
  final Map<String, Uint8List> files = {};

  @override
  Future<Uint8List?> read(String locale, String relPath) async =>
      files['$locale/$relPath'];

  @override
  Future<void> write(String locale, String relPath, Uint8List bytes) async {
    files['$locale/$relPath'] = bytes;
  }

  @override
  Future<void> clear(String locale) async {
    files.removeWhere((k, _) => k.startsWith('$locale/'));
  }
}

Map<String, Uint8List> buildFakePackRoutes() {
  final poiFile = utf8.encode(jsonEncode([
    {'id': 'poi-01', 'title': 'English title', 'description': 'Short.'},
  ]));
  final manifest = {
    'format': 1,
    'locale': packLocale,
    'audioBase': '/audioguide/audio-store',
    'counts': {'locations': 1, 'pois': 1, 'sentences': 0, 'audioFiles': 0},
    'meta': {
      'regions': {'fethiye': 'Fethiye Bay'},
      'locations': {'gemiler': 'Gemiler'},
      'trails': <String, String>{},
    },
    'locations': {
      'gemiler': {
        'file': 'fethiye/gemiler/poi.json',
        'sha256': sha256.convert(poiFile).toString(),
        'pois': 1,
        'sentences': 0,
        'audioFiles': 0,
      },
    },
    'digest': 'd1gest',
  };
  final manifestBytes = Uint8List.fromList(utf8.encode(jsonEncode(manifest)));
  return {
    '$baseUrl/packs/$packLocale/manifest.json': manifestBytes,
    '$baseUrl/packs/$packLocale/fethiye/gemiler/poi.json': poiFile,
  };
}

LangPackService makeService(FakeHttpClient http, FakeStorage storage) {
  return LangPackService(
    httpClient: http,
    storage: storage,
    baseUrl: baseUrl,
    readSetting: AppSettings().read,
    writeSetting: AppSettings().write,
  );
}

ProviderContainer freshContainer(LangPackService service, {String? savedLocale}) {
  AppSettings().remove(LangPackService.indexKey);
  AppSettings().remove(langPacksCachedKey);
  if (savedLocale == null) {
    AppSettings().remove('app_locale');
  } else {
    AppSettings().write('app_locale', savedLocale);
  }
  final container = ProviderContainer(
    overrides: [langPackServiceProvider.overrideWithValue(service)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  initTestDatabase();

  test('N-F11: retryFailedPackDownload повторяет упавшую скачку для запрошенной локали', () async {
    // Локаль en активна (restore), но «сети нет» — стартовая скачка упала.
    final http = FakeHttpClient({});
    final service = makeService(http, FakeStorage());
    final container = freshContainer(service, savedLocale: 'en');
    container.listen(languagePackWatcherProvider, (_, _) {});
    await pumpEventQueue();

    expect(
      container.read(localeProvider),
      const Locale('ru'),
      reason: 'A8-2: pack не готов — UI удержан на bundled-языке до retry',
    );
    final callsAfterFail = http.callCount;
    expect(callsAfterFail, greaterThan(0), reason: 'стартовый бутстрап был (и упал)');
    expect(service.isDownloaded(packLocale), isFalse);
    expect(
      container.read(languagePackStatusProvider(const Locale('en'))),
      isA<LanguagePackFailed>(),
    );

    // Сеть вернулась: маршруты появились, вызываем retry (как resume/online).
    http.routes.addAll(buildFakePackRoutes());
    await retryFailedPackDownload(container.read);

    expect(http.callCount, greaterThan(callsAfterFail),
        reason: 'N-F11: после возврата сети скачка повторена автоматически');
    expect(service.isDownloaded(packLocale), isTrue);
    expect(container.read(activePackLocaleProvider), packLocale);
  });

  test('N-F11: retry при уже скачанном pack’е — no-op, лишних запросов нет', () async {
    final http = FakeHttpClient(buildFakePackRoutes());
    final service = makeService(http, FakeStorage());
    final container = freshContainer(service, savedLocale: 'en');
    container.listen(languagePackWatcherProvider, (_, _) {});
    for (var i = 0; i < 100 && !service.isDownloaded(packLocale); i++) {
      await pumpEventQueue();
    }
    expect(service.isDownloaded(packLocale), isTrue);
    final callsAfterDownload = http.callCount;

    await retryFailedPackDownload(container.read);
    await pumpEventQueue();

    expect(http.callCount, callsAfterDownload,
        reason: 'pack уже ready — повторного запроса нет');
  });

  test('N-F11: retry для дефолтной локали (ru) — no-op', () async {
    final http = FakeHttpClient({});
    final service = makeService(http, FakeStorage());
    final container = freshContainer(service, savedLocale: 'ru');

    await retryFailedPackDownload(container.read);
    await pumpEventQueue();

    expect(http.callCount, 0, reason: 'ru-RU — в бандле, сеть не трогаем');
  });
}
