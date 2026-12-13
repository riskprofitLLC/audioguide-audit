// N9/N8: web-реализация хранилища кеша аудио пака
// (CacheBackedPackAudioStorage) поверх фейкового Cache API
// (MemoryCacheStorageApi) — round-trip'ы, LRU-eviction, purge.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/services/web_cache_api.dart';
import 'package:island_guide/features/audio/services/pack_audio_cache_cache_api.dart';


void main() {
  group('CacheBackedPackAudioStorage: round-trip через Cache API fake', () {
    test('write → read → has; read несуществующего → null', () async {
      final storage = CacheBackedPackAudioStorage(MemoryCacheStorageApi());
      const url = 'https://h/audio-store/en-US/fethiye/gemiler/001.mp3';
      final bytes = Uint8List.fromList([1, 2, 3, 4]);

      expect(await storage.read(url), isNull);
      expect(await storage.has(url), isFalse);

      await storage.write(url, bytes);

      expect(await storage.read(url), bytes);
      expect(await storage.has(url), isTrue);
      // На web нет локального файла — воспроизведение из байтов (blob).
      expect(await storage.cachedFilePath(url), isNull);
    });

    test('записи лежат в именованном кеше, индекс — отдельной записью', () async {
      final caches = MemoryCacheStorageApi();
      final storage = CacheBackedPackAudioStorage(caches, cacheName: 'pack-audio-test');
      const url = 'https://h/audio-store/en-US/a/001.mp3';
      await storage.write(url, Uint8List.fromList([9]));

      final cache = await caches.open('pack-audio-test');
      expect(await cache.match(url), [9]);
      final keys = await cache.keys();
      expect(keys, contains(url));
      expect(keys, contains('https://pack-audio.invalid/index.json'));
    });

    test('entries() отражает записанное (url + size)', () async {
      final storage = CacheBackedPackAudioStorage(MemoryCacheStorageApi());
      const url = 'https://h/audio-store/en-US/a/001.mp3';
      await storage.write(url, Uint8List(7));
      final entries = await storage.entries();
      expect(entries, hasLength(1));
      expect(entries.single.url, url);
      expect(entries.single.sizeBytes, 7);
    });

    test('N-F2: read не перезаписывает запись-индекс сразу, flushIndex — записывает', () async {
      final caches = MemoryCacheStorageApi();
      final storage = CacheBackedPackAudioStorage(caches);
      const url = 'https://h/audio-store/en-US/a/001.mp3';
      await storage.write(url, Uint8List(7));
      final cache = await caches.open('pack-audio');
      final indexKey = 'https://pack-audio.invalid/index.json';
      final savedAtWrite = (await cache.match(indexKey))!;

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await storage.read(url);

      // N-F2: запись-индекс в кеше НЕ тронута сразу после read...
      expect((await cache.match(indexKey))!, savedAtWrite);
      // ...но в памяти lastAccess уже обновился.
      final inMemory = (await storage.entries()).single.lastAccessMs;
      final onDisk = jsonDecode(utf8.decode(savedAtWrite)) as Map;
      final diskLastAccess = (onDisk[url] as Map)['lastAccess'] as int;
      expect(inMemory, greaterThan(diskLastAccess));

      // flushIndex записывает индекс в кеш.
      await storage.flushIndex();
      final afterFlush = (await cache.match(indexKey))!;
      expect(afterFlush, isNot(savedAtWrite));
      final flushed = jsonDecode(utf8.decode(afterFlush)) as Map;
      expect((flushed[url] as Map)['lastAccess'] as int, inMemory);
    });
  });

  group('CacheBackedPackAudioStorage: N8 eviction/purge', () {
    test('превышение потолка удаляет самые старые записи', () async {
      final storage =
          CacheBackedPackAudioStorage(MemoryCacheStorageApi(), maxBytes: 10);
      const u1 = 'https://h/audio-store/en-US/a/001.mp3';
      const u2 = 'https://h/audio-store/en-US/a/002.mp3';
      const u3 = 'https://h/audio-store/en-US/a/003.mp3';
      await storage.write(u1, Uint8List(5));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await storage.write(u2, Uint8List(5));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await storage.write(u3, Uint8List(5));

      expect(await storage.has(u1), isFalse);
      expect(await storage.has(u2), isTrue);
      expect(await storage.has(u3), isTrue);
    });

    test('delete удаляет запись и индекс; clearAll чистит весь кеш', () async {
      final caches = MemoryCacheStorageApi();
      final storage = CacheBackedPackAudioStorage(caches);
      const u1 = 'https://h/a/1.mp3';
      const u2 = 'https://h/a/2.mp3';
      await storage.write(u1, Uint8List.fromList([1]));
      await storage.write(u2, Uint8List.fromList([2]));

      expect(await storage.delete(u1), isTrue);
      expect(await storage.has(u1), isFalse);
      expect((await storage.entries()).map((e) => e.url), [u2]);

      expect(await storage.clearAll(), 1);
      // N7-A4: clearAll оставляет в кеше tombstone (_clearedAt) —
      // чужой отложенный save не «воскресит» удалённые записи.
      final cache = await caches.open('pack-audio');
      final indexBytes =
          await cache.match('https://pack-audio.invalid/index.json');
      final disk = jsonDecode(utf8.decode(indexBytes!)) as Map<String, dynamic>;
      expect(disk['_clearedAt'], isNotNull);
      expect(await storage.entries(), isEmpty);
    });
  });
}
