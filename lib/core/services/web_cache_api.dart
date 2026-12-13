/// Минимальная платформенно-независимая обёртка над Cache API браузера.
///
/// Чистый Dart (без dart:js_interop), чтобы реализации хранилищ поверх
/// него тестировались в VM через [MemoryCacheStorageApi]. Реальный
/// адаптер — web_cache_api_web.dart (js_interop, только для web-сборки).
library;

import 'dart:typed_data';


/// Доступ к именованным кешам (аналог `window.caches`).
abstract class CacheStorageApi {

  /// Открывает (создаёт при отсутствии) кеш с именем [name].
  Future<CacheApi> open(String name);


  /// Удаляет кеш целиком. true, если кеш существовал.
  Future<bool> deleteCache(String name);


  /// Имена всех существующих кешей.
  Future<List<String>> cacheNames();
}


/// Один именованный кеш (аналог `Cache`).
abstract class CacheApi {

  /// Байты записи по ключу-URL или null, если записи нет.
  Future<Uint8List?> match(String url);


  Future<void> put(String url, Uint8List bytes);


  /// Ключи-URL всех записей кеша.
  Future<List<String>> keys();


  /// Удаляет запись. true, если запись существовала.
  Future<bool> delete(String url);
}


/// N-F6: выбор реализации CacheStorageApi по доступности Cache API.
/// [webFactory] вызывается только когда Cache API есть — на http origin
/// (`window.caches === undefined`) подставляется [MemoryCacheStorageApi].
/// Вынесено в чистый Dart, чтобы решение покрывалось VM-тестом.
CacheStorageApi cacheStorageOrMemory({
  required bool cachesAvailable,
  required CacheStorageApi Function() webFactory,
}) =>
    cachesAvailable ? webFactory() : MemoryCacheStorageApi();


/// In-memory реализация — фейк Cache API для тестов и фолбэк, когда
/// настоящий Cache API недоступен (web-фабрики хранилищ на http origin
/// подставляют её вместо [WebCacheStorageApi], см. N-F6 в
/// lang_pack_storage_web.dart).
final class MemoryCacheStorageApi implements CacheStorageApi {

  final Map<String, MemoryCache> _caches = {};


  @override
  Future<CacheApi> open(String name) async =>
      _caches.putIfAbsent(name, () => MemoryCache());


  @override
  Future<bool> deleteCache(String name) async => _caches.remove(name) != null;


  @override
  Future<List<String>> cacheNames() async => _caches.keys.toList()..sort();
}


final class MemoryCache implements CacheApi {

  final Map<String, Uint8List> _entries = {};


  @override
  Future<Uint8List?> match(String url) async => _entries[url];


  @override
  Future<void> put(String url, Uint8List bytes) async {
    _entries[url] = Uint8List.fromList(bytes);
  }


  @override
  Future<List<String>> keys() async => _entries.keys.toList()..sort();


  @override
  Future<bool> delete(String url) async => _entries.remove(url) != null;
}
