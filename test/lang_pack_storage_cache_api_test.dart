// N9/N11: web-реализация хранилища языковых паков
// (CacheBackedLangPackStorage) поверх фейкового Cache API — round-trip'ы
// и коммит staging → main, включая удаление stale-записей прежней версии
// пака из основного кеша (N11).

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/services/web_cache_api.dart';
import 'package:island_guide/features/content/services/lang_pack_storage_cache_api.dart';


Uint8List bytesOf(String s) => Uint8List.fromList(utf8.encode(s));


/// N-F6: Cache API, который падает на любой операции (как window.caches
/// на http origin — там геттер бросает TypeError).
class ThrowingCacheStorageApi implements CacheStorageApi {
  @override
  Future<CacheApi> open(String name) async => throw StateError('caches unavailable');

  @override
  Future<bool> deleteCache(String name) async => throw StateError('caches unavailable');

  @override
  Future<List<String>> cacheNames() async => throw StateError('caches unavailable');
}


void main() {
  group('CacheBackedLangPackStorage: round-trip', () {
    test('write → read, вложенный relPath; read чужого файла → null', () async {
      final storage = CacheBackedLangPackStorage(MemoryCacheStorageApi());
      await storage.write('en-US', 'fethiye/gemiler/poi.json', bytesOf('{"a":1}'));

      expect(utf8.decode((await storage.read('en-US', 'fethiye/gemiler/poi.json'))!), '{"a":1}');
      expect(await storage.read('en-US', 'no/such.json'), isNull);
      expect(await storage.read('fr-FR', 'fethiye/gemiler/poi.json'), isNull);
    });

    test('clear удаляет кеш локали целиком, чужие кеши не тронуты', () async {
      final caches = MemoryCacheStorageApi();
      final storage = CacheBackedLangPackStorage(caches);
      await storage.write('en-US', 'a.json', bytesOf('1'));
      await storage.write('fr-FR', 'b.json', bytesOf('2'));

      await storage.clear('en-US');

      expect(await caches.cacheNames(), ['lang-pack-fr-FR']);
      expect(await storage.read('en-US', 'a.json'), isNull);
      expect(utf8.decode((await storage.read('fr-FR', 'b.json'))!), '2');
    });
  });

  group('CacheBackedLangPackStorage.commit (N11)', () {
    test('staging копируется в main, staging-кеш удаляется', () async {
      final caches = MemoryCacheStorageApi();
      final storage = CacheBackedLangPackStorage(caches);
      await storage.write('en-US.staging', 'fethiye/gemiler/poi.json', bytesOf('new'));
      await storage.write('en-US.staging', 'manifest.json', bytesOf('m'));

      await storage.commit(
        'en-US.staging',
        'en-US',
        ['fethiye/gemiler/poi.json', 'manifest.json'],
      );

      expect(utf8.decode((await storage.read('en-US', 'fethiye/gemiler/poi.json'))!), 'new');
      expect(utf8.decode((await storage.read('en-US', 'manifest.json'))!), 'm');
      expect(await caches.cacheNames(), isNot(contains('lang-pack-en-US.staging')));
    });

    test('N11: записи прежней версии пака удаляются из основного кеша', () async {
      final caches = MemoryCacheStorageApi();
      final storage = CacheBackedLangPackStorage(caches);
      // Прежняя версия пака: два файла локаций + манифест.
      await storage.write('en-US', 'fethiye/gemiler/poi.json', bytesOf('old-gemiler'));
      await storage.write('en-US', 'lykia/kekova/poi.json', bytesOf('old-kekova'));
      await storage.write('en-US', 'manifest.json', bytesOf('old-manifest'));
      // Новая версия: kekova из пака ушла, gemiler обновился.
      await storage.write('en-US.staging', 'fethiye/gemiler/poi.json', bytesOf('new-gemiler'));
      await storage.write('en-US.staging', 'manifest.json', bytesOf('new-manifest'));

      await storage.commit(
        'en-US.staging',
        'en-US',
        ['fethiye/gemiler/poi.json', 'manifest.json'],
      );

      expect(utf8.decode((await storage.read('en-US', 'fethiye/gemiler/poi.json'))!), 'new-gemiler');
      expect(utf8.decode((await storage.read('en-US', 'manifest.json'))!), 'new-manifest');
      // Stale-запись kekova удалена.
      expect(await storage.read('en-US', 'lykia/kekova/poi.json'), isNull,
          reason: 'файл, которого нет в новой версии пака, вычищен из кеша');
      final mainCache = await caches.open('lang-pack-en-US');
      final keys = await mainCache.keys();
      expect(keys, hasLength(2));
    });

    test('commit без staging — no-op, основной кеш не тронут', () async {
      final storage = CacheBackedLangPackStorage(MemoryCacheStorageApi());
      await storage.write('en-US', 'old.json', bytesOf('old'));

      await storage.commit('en-US.staging', 'en-US', const []);

      expect(utf8.decode((await storage.read('en-US', 'old.json'))!), 'old');
    });
  });

  group('N-F6: хранилище паков деградирует при недоступном Cache API', () {
    test('read при падающем Cache API → null (фолбэк на бандл), без исключения', () async {
      final storage = CacheBackedLangPackStorage(ThrowingCacheStorageApi());
      expect(await storage.read('en-US', 'manifest.json'), isNull);
    });

    test('clear при падающем Cache API — no-op, не бросает', () async {
      final storage = CacheBackedLangPackStorage(ThrowingCacheStorageApi());
      await storage.clear('en-US'); // не должно бросать
    });
  });

  group('N-F7: MemoryCacheStorageApi — рабочий in-memory фолбэк Cache API', () {
    test('контракт CacheStorageApi: open/put/match/delete/deleteCache/cacheNames', () async {
      final caches = MemoryCacheStorageApi();
      final cache = await caches.open('x');
      expect(await cache.match('https://h/a'), isNull);
      await cache.put('https://h/a', bytesOf('1'));
      await cache.put('https://h/b', bytesOf('2'));
      expect(utf8.decode((await cache.match('https://h/a'))!), '1');
      expect(await cache.keys(), ['https://h/a', 'https://h/b']);
      expect(await cache.delete('https://h/a'), isTrue);
      expect(await cache.delete('https://h/a'), isFalse);
      expect(await caches.cacheNames(), ['x']);
      expect(await caches.deleteCache('x'), isTrue);
      expect(await caches.deleteCache('x'), isFalse);
      expect(await caches.cacheNames(), isEmpty);
    });

    test('хранилище паков поверх MemoryCacheStorageApi — полный round-trip (фолбэк N-F6)', () async {
      final storage = CacheBackedLangPackStorage(MemoryCacheStorageApi());
      await storage.write('en-US', 'manifest.json', bytesOf('{"m":1}'));
      expect(utf8.decode((await storage.read('en-US', 'manifest.json'))!), '{"m":1}');
    });
  });
}
