import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'web_cache_api.dart';


/// Реальный адаптер Cache API браузера (`window.caches`) поверх
/// чистого интерфейса [CacheStorageApi]. Только web-сборка.
final class WebCacheStorageApi implements CacheStorageApi {

  /// N-F6: доступен ли Cache API на этом origin. На http (небезопасный
  /// контекст) `window.caches === undefined` — проверяем наличие свойства
  /// и сам объект в try/catch (геттер может бросить TypeError).
  static bool get isAvailable {
    try {
      final w = web.window as JSObject;
      if (!w.hasProperty('caches'.toJS).toDart) return false;
      return w.getProperty('caches'.toJS) != null;
    } catch (_) {
      return false;
    }
  }


  @override
  Future<CacheApi> open(String name) async =>
      WebCache(await web.window.caches.open(name).toDart);


  @override
  Future<bool> deleteCache(String name) async =>
      (await web.window.caches.delete(name).toDart).toDart;


  @override
  Future<List<String>> cacheNames() async {
    final keys = (await web.window.caches.keys().toDart).toDart;
    return [for (final k in keys) k.toDart];
  }
}


final class WebCache implements CacheApi {

  WebCache(this._cache);

  final web.Cache _cache;


  @override
  Future<Uint8List?> match(String url) async {
    final response = await _cache.match(web.Request(url.toJS)).toDart;
    if (response == null) return null;
    final buffer = await response.arrayBuffer().toDart;
    return Uint8List.view(buffer.toDart);
  }


  @override
  Future<void> put(String url, Uint8List bytes) async {
    await _cache
        .put(web.Request(url.toJS), web.Response(bytes.toJS))
        .toDart;
  }


  @override
  Future<List<String>> keys() async {
    final requests = (await _cache.keys().toDart).toDart;
    return [for (final r in requests) r.url];
  }


  @override
  Future<bool> delete(String url) async =>
      (await _cache.delete(web.Request(url.toJS)).toDart).toDart;
}
