import '../../../core/services/web_cache_api.dart';
import '../../../core/services/web_cache_api_web.dart';
import 'lang_pack_storage_base.dart';
import 'lang_pack_storage_cache_api.dart';


/// Фабрика хранилища языковых паков (платформенная): web — поверх
/// реального Cache API браузера через [WebCacheStorageApi].
///
/// N-F6: на http origin Cache API недоступен (`window.caches == undefined`,
/// любой вызов бросает TypeError) — тогда in-memory фолбэк на сессию:
/// пак скачивается и работает до reload, но не переживает его. Без этого
/// EN-пак был бы целиком недоступен на любом небезопасном превью-хосте.
LangPackStorage createLangPackStorage() =>
    CacheBackedLangPackStorage(
      cacheStorageOrMemory(
        cachesAvailable: WebCacheStorageApi.isAvailable,
        webFactory: WebCacheStorageApi.new,
      ),
    );
