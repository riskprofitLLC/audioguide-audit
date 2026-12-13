// B1-регрессия: относительные URL языкового пакета
// (`/audioguide/audio-store/<locale>/…`) обязаны резолвиться в
// абсолютный remote-URL, а не считаться ассетами бандла.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/audio_url.dart';

// Совместимость прежнего импорта (audio_gateway.dart) покрыта
// test/poi_pack_audio_test.dart — он импортирует isRemoteAudioPath оттуда.

/// Реальный вид URL из живого en-US пака (tool/build_lang_pack.py:
/// DEFAULT_AUDIO_BASE = '/audioguide/audio-store').
const String packUrl =
    '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3';

void main() {
  group('isRemoteAudioPath', () {
    test('http(s) URL — удалённый путь', () {
      expect(
        isRemoteAudioPath(
          'https://ednar.duckdns.org/audioguide/audio-store/en-US/a.mp3',
        ),
        isTrue,
      );
    });

    test('root-относительный URL пака — удалённый (B1)', () {
      expect(isRemoteAudioPath(packUrl), isTrue);
    });

    test('ассетный путь — не удалённый', () {
      expect(
        isRemoteAudioPath('content/fethiye/gemiler/audio/way/poi-01/001.mp3'),
        isFalse,
      );
      expect(isRemoteAudioPath('assets/content/x.mp3'), isFalse);
    });
  });

  group('resolveAudioUrl', () {
    test('http(s) возвращается как есть', () {
      const absolute =
          'https://ednar.duckdns.org/audioguide/audio-store/en-US/a.mp3';
      expect(resolveAudioUrl(absolute), absolute);
    });

    test('ассетный путь возвращается как есть', () {
      const asset = 'content/fethiye/gemiler/audio/way/poi-01/001.mp3';
      expect(resolveAudioUrl(asset), asset);
    });

    test('URL пака резолвится против базы приложения (каталог с base-href)', () {
      final resolved = resolveAudioUrl(
        packUrl,
        base: Uri.parse('https://ednar.duckdns.org/audioguide/'),
      );
      expect(
        resolved,
        'https://ednar.duckdns.org/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3',
      );
      // Резолвнутый URL — удалённый источник, не ассет.
      expect(isRemoteAudioPath(resolved), isTrue);
    });

    test('N-F13: root-относительный путь относится к корню хоста, а не к каталогу приложения', () {
      // Хост отдаёт сборку из корня (base = origin): файл audio-store
      // лежит по полному пути /audioguide/audio-store/…, а не /audio-store/….
      final resolved = resolveAudioUrl(
        packUrl,
        base: Uri.parse('https://host.example/'),
      );
      expect(
        resolved,
        'https://host.example/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3',
      );
    });

    test('N-F13: база-каталог приложения (прод) — тот же абсолютный путь, что и по корню хоста', () {
      // Prod: base = …/audioguide/ (base-href). Root-относительный путь
      // резолвится в тот же URL, что и раньше (без регрессии прода).
      final resolved = resolveAudioUrl(
        packUrl,
        base: Uri.parse('https://preview.example.com/guide/'),
      );
      expect(
        resolved,
        'https://preview.example.com/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3',
      );
    });

    test('N-F13: кастомный путь деплоя — пути пака резолвятся от корня хоста', () {
      const custom = '/custom/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3';
      final resolved = resolveAudioUrl(
        custom,
        base: Uri.parse('https://h.example/app/'),
      );
      expect(
        resolved,
        'https://h.example/custom/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3',
      );
    });

    test('продакшен-база резолва — origin приложения + базовый путь', () {
      // Прод-семантика проверяется чистым хелпером с явным origin:
      // дефолт под тестом намеренно пустой (V1 audit-code2).
      expect(
        audioBaseForOrigin('https://ednar.duckdns.org').toString(),
        'https://ednar.duckdns.org/audioguide/',
      );
      expect(
        resolveAudioUrl(
          packUrl,
          base: audioBaseForOrigin('https://ednar.duckdns.org'),
        ),
        'https://ednar.duckdns.org$packUrl',
      );
    });

    test('V1 audit-code2: дефолтная база под тестом без хоста', () {
      // Тесты бегут на VM, условный импорт подставляет io-вариант.
      expect(defaultAudioBase().host, isEmpty);
    });
  });
}
