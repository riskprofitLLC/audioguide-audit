// F2 (аудит 6): запись в LRU-кеш best-effort — при недоступном хранилище
// (ENOSPC/quota/документы = файл) write не бросает исключение, partial-файл
// зачищается, а байты уходят во временную копию ВНЕ индекса: плеер играет
// их по file-URI через cachedRemoteAudioSource.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:island_guide/features/audio/services/background_audio_io.dart';
import 'package:island_guide/features/audio/services/pack_audio_cache_io.dart';


late Directory tempRoot;

late File blocker;

late Directory tempDir;


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('pack_cache_unwritable');
    addTearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });
    // documents dir «сломан»: это ФАЙЛ, каталог pack_audio под ним не создать.
    blocker = File('${tempRoot.path}/blocker')..writeAsBytesSync([0]);
    tempDir = Directory('${tempRoot.path}/tmp')..createSync();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return blocker.path;
        }
        if (call.method == 'getTemporaryDirectory') {
          return tempDir.path;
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
    backgroundAudioTrackTitle = null;
  });

  const url =
      'https://h/audio-store/en-US/fethiye/gemiler/no-way/poi-01/001.mp3';
  final bytes = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 1, 2, 3]);

  group('PackAudioCacheStorageIo: недоступный кеш (F2)', () {
    test('write не бросает, partial-файла нет, байты — во временной копии', () async {
      final storage = PackAudioCacheStorageIo();

      // Не должно бросить (раньше исключение уходило вверх через setAsset).
      await storage.write(url, bytes);

      // В LRU-кеше записи нет, partial-файла нет.
      expect(await storage.has(url), isFalse);
      expect(await storage.entries(), isEmpty);
      expect(Directory('${blocker.path}/pack_audio').existsSync(), isFalse);

      // Но локальный файл для плеера есть — вне индекса, во временном каталоге.
      final path = await storage.cachedFilePath(url);
      expect(path, isNotNull);
      expect(path, startsWith('${tempDir.path}/pack_audio_tmp/'));
      expect(File(path!).readAsBytesSync(), bytes);
    });

    test('cachedRemoteAudioSource играет из временной копии, тег — фолбэк имени', () async {
      final source = await cachedRemoteAudioSource(url, bytes);

      final uriSource = source as UriAudioSource;
      expect(uriSource.uri.scheme, 'file');
      final file = File(uriSource.uri.toFilePath());
      expect(file.existsSync(), isTrue);
      expect(file.readAsBytesSync(), bytes);
    });

    test('delete удаляет и временную копию', () async {
      final storage = PackAudioCacheStorageIo();
      await storage.write(url, bytes);
      final path = await storage.cachedFilePath(url);
      expect(path, isNotNull);

      await storage.delete(url);

      expect(await storage.cachedFilePath(url), isNull);
      expect(File(path!).existsSync(), isFalse);
    });

    test('clearAll чистит временные копии и возвращает их число', () async {
      final storage = PackAudioCacheStorageIo();
      await storage.write(url, bytes);

      final removed = await storage.clearAll();

      expect(removed, 1);
      expect(await storage.cachedFilePath(url), isNull);
      expect(Directory('${tempDir.path}/pack_audio_tmp').existsSync(), isFalse);
    });
  });
}
