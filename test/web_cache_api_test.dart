// N-F6: регрессия — на http origin `window.caches === undefined`,
// фабрики хранилищ обязаны отдавать in-memory фолбэк, а не падать
// на обращении к Cache API.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/services/web_cache_api.dart';


void main() {
  test('caches === undefined → фабрика возвращает MemoryCacheStorageApi', () {
    final storage = cacheStorageOrMemory(
      cachesAvailable: false,
      webFactory: () => throw StateError('web-фабрика не должна вызываться'),
    );

    expect(storage, isA<MemoryCacheStorageApi>());
  });

  test('caches доступен → используется web-фабрика', () {
    final sentinel = MemoryCacheStorageApi();
    final storage = cacheStorageOrMemory(
      cachesAvailable: true,
      webFactory: () => sentinel,
    );

    expect(identical(storage, sentinel), isTrue);
  });

  test('MemoryCacheStorageApi: round-trip и изоляция кешей', () async {
    final caches = MemoryCacheStorageApi();
    final cache = await caches.open('lang-pack-de-DE');
    await cache.put('https://x/manifest.json', Uint8List.fromList([1, 2, 3]));

    expect(await cache.match('https://x/manifest.json'), [1, 2, 3]);
    expect(await caches.cacheNames(), ['lang-pack-de-DE']);
    expect(await caches.deleteCache('lang-pack-de-DE'), isTrue);
    expect(await caches.cacheNames(), isEmpty);
  });
}
