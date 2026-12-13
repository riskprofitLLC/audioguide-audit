// O2 (аудит 7): отложенная запись LRU-индекса сбрасывается глобальным
// flushAllPendingPackAudioIndexes (пауза/закрытие приложения в app.dart),
// а неудачная запись индекса не глушится — уходит в лог и счётчик
// packAudioIndexWriteFailures.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/services/web_cache_api.dart';
import 'package:island_guide/features/audio/services/pack_audio_cache.dart';
import 'package:island_guide/features/audio/services/pack_audio_cache_cache_api.dart';


late Directory tempRoot;


const u1 = 'https://h/audio-store/en-US/a/001.mp3';


Map<String, dynamic> _diskIndexIo() =>
    jsonDecode(utf8.decode(
      File('${tempRoot.path}/pack_audio/index.json').readAsBytesSync(),
    )) as Map<String, dynamic>;


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('pack_cache_flush');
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
    packAudioIndexWriteFailures = 0;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
  });

  group('O2: flushAllPendingPackAudioIndexes', () {
    test('сбрасывает отложенную запись LRU-индекса io-хранилища', () async {
      final storage = PackAudioCacheStorageIo(
        indexFlushDelay: const Duration(seconds: 60),
      );

      await storage.write(u1, Uint8List.fromList([1]));
      // Имитируем потерю индексного файла после записи: отложенный save
      // (по таймеру 60 с) — единственный, кто вернёт запись на диск.
      File('${tempRoot.path}/pack_audio/index.json').deleteSync();
      await storage.read(u1); // LRU-touch → таймер отложенного save
      expect(File('${tempRoot.path}/pack_audio/index.json').existsSync(), isFalse);

      await flushAllPendingPackAudioIndexes();

      final disk = _diskIndexIo();
      expect(disk.keys, contains(u1));
    });

    test('сбрасывает отложенную запись индекса Cache API-хранилища', () async {
      final caches = MemoryCacheStorageApi();
      final storage = CacheBackedPackAudioStorage(
        caches,
        indexFlushDelay: const Duration(seconds: 60),
      );

      await storage.write(u1, Uint8List.fromList([1]));
      final cache = await caches.open('pack-audio');
      await cache.delete('https://pack-audio.invalid/index.json');
      await storage.read(u1); // touch → отложенный save
      expect(
        await cache.match('https://pack-audio.invalid/index.json'),
        isNull,
      );

      await flushAllPendingPackAudioIndexes();

      final indexBytes =
          await cache.match('https://pack-audio.invalid/index.json');
      expect(indexBytes, isNotNull);
      final disk = jsonDecode(utf8.decode(indexBytes!)) as Map<String, dynamic>;
      expect(disk.keys, contains(u1));
    });
  });

  group('O2: ошибки записи индекса не глушатся', () {
    test('немедленный save при сбое диска увеличивает счётчик', () async {
      final storage = PackAudioCacheStorageIo();
      // index.json — каталог: writeAsString падает.
      final dir = Directory('${tempRoot.path}/pack_audio')
        ..createSync(recursive: true);
      Directory('${dir.path}/index.json').createSync();

      await storage.write(u1, Uint8List.fromList([1]));

      expect(packAudioIndexWriteFailures, greaterThan(0));
    });

    test('отложенный save по таймеру при сбое диска тоже пишет в счётчик', () async {
      final storage = PackAudioCacheStorageIo(
        indexFlushDelay: const Duration(milliseconds: 30),
      );

      await storage.write(u1, Uint8List.fromList([1])); // индекс записался
      File('${tempRoot.path}/pack_audio/index.json').deleteSync();
      Directory('${tempRoot.path}/pack_audio/index.json').createSync();
      await storage.read(u1); // touch → отложенный save через 30 мс

      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(packAudioIndexWriteFailures, greaterThan(0));
    });
  });
}
