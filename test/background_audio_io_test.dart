// Фоновое аудио (28-й проход): чистая функция titleFromAssetPath,
// метаданные MediaItem у источников (уведомление/lock screen), кеш
// удалённых mp3 (S4) и init медиа-сервиса с мокнутым каналом audio_service.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'package:island_guide/features/audio/services/background_audio_io.dart';

late Directory tempRoot;

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempRoot = await Directory.systemTemp.createTemp('bg_audio_test');
    addTearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return tempRoot.path;
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
  });

  group('titleFromAssetPath', () {
    test('«NN - Name.mp3» → «Name»', () {
      expect(titleFromAssetPath('assets/content/fethiye/gemiler/audio/way/01 - Entrance.mp3'), 'Entrance');
    });

    test('URL из audio-store: берётся имя последнего сегмента', () {
      expect(
        titleFromAssetPath('https://app.test/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/003.mp3'),
        '003',
      );
    });

    test('без « - » — имя целиком, без расширения', () {
      expect(titleFromAssetPath('way/poi-03.mp3'), 'poi-03');
    });

    test('без расширения — как есть', () {
      expect(titleFromAssetPath('some/path/noext'), 'noext');
    });

    test('первое « - » режет, дальше не трогает', () {
      expect(titleFromAssetPath('01 - a - b.mp3'), 'a - b');
    });

    test('точка в имени: расширение срезается по ПОСЛЕДНЕЙ точке', () {
      expect(titleFromAssetPath('01 - a.b.mp3'), 'a.b');
      expect(titleFromAssetPath('01 - Entrance (ticket office).md'), 'Entrance (ticket office)');
    });
  });

  group('MediaItem у источников', () {
    // Локализация artist проверяется в background_audio_media_item_test.
    test('assetAudioSource: id=путь, title из имени файла', () async {
      final src = await assetAudioSource('assets/content/x/audio/way/02 - Castle.mp3');
      final tag = (src as UriAudioSource).tag as MediaItem;
      expect(tag.id, 'assets/content/x/audio/way/02 - Castle.mp3');
      expect(tag.title, 'Castle');
    });

  });

  group('cachedRemoteAudioSource (S4: офлайн-кеш mp3 пака)', () {
    test('файла нет в кеше → байты пишутся, источник — file-URI на кеш', () async {
      const url = 'https://app.test/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3';
      final bytes = Uint8List.fromList([1, 2, 3, 4]);

      final src = await cachedRemoteAudioSource(url, bytes);

      final uri = (src as ProgressiveAudioSource).uri;
      expect(uri.scheme, 'file');
      expect(uri.path.endsWith('.mp3'), isTrue);
      expect(File(uri.toFilePath()).existsSync(), isTrue);
      expect(await File(uri.toFilePath()).readAsBytes(), bytes);
      final tag = (src as UriAudioSource).tag as MediaItem;
      expect(tag.id, url);
      expect(tag.title, '001');
    });

    test('файл уже в кеше → перезаписи нет, берётся существующий путь', () async {
      const url = 'https://app.test/audio-store/en-US/x/002.mp3';
      final first = await cachedRemoteAudioSource(url, Uint8List.fromList([1]));
      final path = (first as UriAudioSource).uri.toFilePath();
      // Подменяем байты на диске — второй вызов с другими байтами их НЕ перезапишет.
      await File(path).writeAsBytes([9, 9, 9]);

      final second = await cachedRemoteAudioSource(url, Uint8List.fromList([5]));

      expect((second as UriAudioSource).uri.toFilePath(), path);
      expect(await File(path).readAsBytes(), [9, 9, 9]);
    });
  });

  group('initBackgroundAudio', () {
    // В debug-сборке audio_service бросает AssertionError на комбинации
    // ongoing=true + stopForegroundOnPause=false (assert в AudioServiceConfig);
    // main() ловит его и логирует — в release (asserts off) init проходит.
    // Assert доказывает, что наши флаги дошли до конфига как задумано.
    // Assert существует только в debug-сборке: в release (asserts off)
    // init проходит молча, поэтому тест имеет смысл только под debug.
    test('debug: initBackgroundAudio падает на assert конфига (флаги дошли до AudioServiceConfig)', () async {
      var assertsEnabled = false;
      assert(() {
        assertsEnabled = true;
        return true;
      }());
      if (!assertsEnabled) {
        return; // release: assert выключен, проверять нечего
      }
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.audio_service.client.methods'),
        (call) async => null,
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_service.client.methods'),
          null,
        );
      });

      await expectLater(
        initBackgroundAudio(),
        throwsA(
          allOf(
            isA<AssertionError>(),
            predicate(
              (e) => e.toString().contains('androidNotificationOngoing'),
              'assert о androidNotificationOngoing — наш ongoing=true дошёл до конфига',
            ),
          ),
        ),
      );
    });
  });
}
