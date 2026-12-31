import '../../../core/utils/logger.dart';
import '../../../core/services/web_cache_api.dart';
import '../../../core/services/web_cache_api_web.dart';
import 'pack_audio_cache.dart';
import 'pack_audio_cache_cache_api.dart';


bool _warnedNoCacheApi = false;


/// Фабрика хранилища кеша аудио пака (платформенная): web — поверх
/// реального Cache API браузера через [WebCacheStorageApi]; на http
/// origin (Cache API недоступен) — in-memory фолбэк на сессию с
/// одноразовым предупреждением в лог.
PackAudioCacheStorage createPackAudioCacheStorage() {
  if (WebCacheStorageApi.isAvailable) {
    return CacheBackedPackAudioStorage(WebCacheStorageApi());
  }
  if (!_warnedNoCacheApi) {
    _warnedNoCacheApi = true;
    AppLogger.warning(
      '[PackAudioCache] Cache API недоступен (небезопасный origin?) — '
      'аудио пака не кешируется на этом устройстве',
    );
  }
  return CacheBackedPackAudioStorage(MemoryCacheStorageApi());
}
