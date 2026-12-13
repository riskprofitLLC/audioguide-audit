import 'dart:typed_data';

import '../../../core/services/web_cache_api.dart';
import 'lang_pack_storage_base.dart';


/// Хранилище языковых паков поверх Cache API (кеш `lang-pack-<locale>`).
///
/// Чистый Dart над [CacheStorageApi] — на web адаптер
/// [WebCacheStorageApi], в тестах — [MemoryCacheStorageApi].
///
/// Cache API принимает только http(s)-URL ключей, поэтому ключ строится
/// на фиктивном хосте `https://langpack.invalid/...` — это просто
/// идентификатор записи, реальных запросов по нему не идёт.
///
/// N11: [commit] после копирования staging → основной кеш удаляет из
/// основного кеша записи, которых нет в новой версии пака (ключи
/// прежней версии), — иначе stale-записи переживали бы смену версии.
final class CacheBackedLangPackStorage
    implements LangPackStorage, PackStorageCommitter {

  CacheBackedLangPackStorage(this._caches);


  final CacheStorageApi _caches;


  static String keyOf(String locale, String relPath) =>
      'https://langpack.invalid/$locale/$relPath';


  static String cacheNameOf(String locale) => 'lang-pack-$locale';


  Future<CacheApi> _open(String locale) => _caches.open(cacheNameOf(locale));


  @override
  Future<Uint8List?> read(String locale, String relPath) async {
    // N-F6: чтение хранилища — best-effort: любой сбой (недоступный Cache
    // API, квота) трактуется как «файл не скачан» — контент деградирует
    // до бандла, а не падает.
    try {
      final cache = await _open(locale);
      return await cache.match(keyOf(locale, relPath));
    } catch (_) {
      return null;
    }
  }


  @override
  Future<void> write(String locale, String relPath, Uint8List bytes) async {
    final cache = await _open(locale);
    await cache.put(keyOf(locale, relPath), bytes);
  }


  @override
  Future<void> clear(String locale) async {
    // N-F6: очистка — best-effort, не должна маскировать исходную ошибку.
    try {
      await _caches.deleteCache(cacheNameOf(locale));
    } catch (_) {
      // хранилище недоступно — кеш и так пуст.
    }
  }


  /// Своп staging → основной: записи копируются в основной кеш под
  /// ключами основной локали, staging-кеш удаляется. До коммита основной
  /// кеш не тронут — прерванная скачка не смешивает версии файлов.
  ///
  /// N11: после копирования из основного кеша удаляются все ключи, не
  /// входящие в [relPaths] (записи прежней версии пака).
  @override
  Future<void> commit(
    String stagingLocale,
    String locale,
    List<String> relPaths,
  ) async {
    final stagingCache = await _open(stagingLocale);
    // Нет staging (прерванная/несуществующая скачка) — no-op, основной
    // кеш не трогаем (как io-версия с несуществующим каталогом staging).
    if ((await stagingCache.keys()).isEmpty) return;
    final mainCache = await _open(locale);
    final keep = <String>{
      for (final relPath in relPaths) keyOf(locale, relPath),
    };
    for (final relPath in relPaths) {
      final bytes = await stagingCache.match(keyOf(stagingLocale, relPath));
      if (bytes == null) continue;
      await mainCache.put(keyOf(locale, relPath), bytes);
    }
    // N11: stale-записи прежней версии из основного кеша.
    for (final key in await mainCache.keys()) {
      if (!keep.contains(key)) {
        await mainCache.delete(key);
      }
    }
    await _caches.deleteCache(cacheNameOf(stagingLocale));
  }
}
