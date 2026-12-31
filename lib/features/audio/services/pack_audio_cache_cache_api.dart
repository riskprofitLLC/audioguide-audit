import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/services/web_cache_api.dart';
import '../../../core/utils/logger.dart';
import 'pack_audio_cache.dart';
import 'pack_audio_cache_index.dart';


/// Хранилище кеша аудио пака поверх Cache API (браузерный кеш
/// `pack-audio`). Чистый Dart над [CacheStorageApi] — на web адаптер
/// [WebCacheStorageApi], в тестах — [MemoryCacheStorageApi].
///
/// Ключ записи — сам абсолютный http(s)-URL файла (Cache API принимает
/// только такие). Индекс LRU (N8) хранится отдельной записью
/// [_indexKey] внутри того же кеша.
final class CacheBackedPackAudioStorage implements PackAudioCacheStorage {

  CacheBackedPackAudioStorage(
    this._caches, {
    this.cacheName = 'pack-audio',
    int maxBytes = kDefaultPackAudioCacheMaxBytes,
    Duration indexFlushDelay = const Duration(seconds: 2),
  })  : _maxBytes = maxBytes,
        _indexFlushDelay = indexFlushDelay {
    // O2: реестр живых инстансов — для флаша отложенных индексов по lifecycle.
    registerPackAudioCacheStorage(this);
  }


  /// Фиктивный хост для ключа-индекса: Cache API принимает только
  /// http(s)-URL, реальных запросов по нему не идёт.
  static const String _indexUrl =
      'https://pack-audio.invalid/index.json';


  final CacheStorageApi _caches;


  final String cacheName;


  final int _maxBytes;


  /// N-F2: задержка отложенной записи LRU-индекса после чтения.
  final Duration _indexFlushDelay;


  /// N-F2: индекс в памяти — читается из кеша один раз за сессию, запись
  /// после LRU-touch откладывается таймером (запись-индекса в Cache API —
  /// дорогая IndexedDB-операция, полный цикл на каждый read не нужен).
  PackAudioCacheIndex? _index;


  Timer? _indexSaveTimer;


  Future<CacheApi> _open() => _caches.open(cacheName);


  /// F1 (аудит 6): всегда читает запись-индекс из кеша (без memory-кеша) —
  /// нужна для merge-on-save: записи другой вкладки (тот же Cache API)
  /// не должны затираться нашим снимком при save.
  Future<PackAudioCacheIndex> _readIndexFromCache(CacheApi cache) async {
    try {
      final bytes = await cache.match(_indexUrl);
      if (bytes == null) return PackAudioCacheIndex();
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map
          ? PackAudioCacheIndex.fromJson(
              decoded.map((k, v) => MapEntry(k as String, v as Object)),
            )
          : PackAudioCacheIndex();
    } catch (_) {
      return PackAudioCacheIndex();
    }
  }


  Future<PackAudioCacheIndex> _loadIndex(CacheApi cache) async {
    final cached = _index;
    if (cached != null) return cached;
    _index = await _readIndexFromCache(cache);
    return _index!;
  }


  Future<void> _saveIndex(CacheApi cache, PackAudioCacheIndex index) async {
    await cache.put(
      _indexUrl,
      Uint8List.fromList(utf8.encode(jsonEncode(index.toJson()))),
    );
  }


  /// F1 (аудит 6): сохранение со слиянием — перечитываем запись-индекс из
  /// кеша и объединяем (максимум lastAccessMs), чтобы запись другой
  /// вкладки браузера не затиралась нашим снимком.
  Future<void> _saveIndexMerged(CacheApi cache) async {
    final index = await _loadIndex(cache);
    final fromCache = await _readIndexFromCache(cache);
    index.mergeFrom(fromCache);
    await _saveIndex(cache, index);
  }


  /// N-F2: отложенная запись индекса — не чаще одного раза за
  /// [_indexFlushDelay] после серии LRU-touch'ей.
  void _scheduleIndexSave() {
    if (_index == null) return;
    _indexSaveTimer?.cancel();
    _indexSaveTimer = Timer(_indexFlushDelay, () {
      _indexSaveTimer = null;
      // O2: ошибку записи индекса не глушим — лог + счётчик.
      _open()
          .then((cache) => _saveIndexMerged(cache))
          .catchError(notePackAudioIndexWriteFailure);
    });
  }


  /// Немедленная запись индекса (запись файла/очистка — редкие операции).
  Future<void> _saveIndexNow() async {
    _indexSaveTimer?.cancel();
    _indexSaveTimer = null;
    if (_index == null) return;
    try {
      await _saveIndexMerged(await _open());
    } catch (error) {
      // O2: индекс не записался — не мешаем работе кеша, но считаем.
      notePackAudioIndexWriteFailure(error);
    }
  }


  /// Сбрасывает отложенную запись индекса (O2: пауза/закрытие приложения
  /// через [flushAllPendingPackAudioIndexes], тесты).
  @override
  Future<void> flushIndex() => _saveIndexNow();


  /// N8: LRU-eviction до потолка после записи (best-effort).
  /// N-F3: [protectUrl] — только что записанный файл — не кандидат на выселение.
  Future<void> _enforceCap(CacheApi cache, PackAudioCacheIndex index, {String? protectUrl}) async {
    try {
      final evict = urlsToEvictForCap(index.entries(), _maxBytes, protectUrl: protectUrl);
      for (final url in evict) {
        await delete(url);
      }
      if (evict.isNotEmpty) {
        AppLogger.info(
          '[PackAudioCache] LRU-eviction: удалено ${evict.length} файлов до потолка $_maxBytes',
        );
      }
    } catch (error) {
      AppLogger.error('[PackAudioCache] eviction не удался', error: error);
    }
  }


  @override
  Future<Uint8List?> read(String url) async {
    final cache = await _open();
    final bytes = await cache.match(url);
    if (bytes == null) return null;
    // LRU: чтение обновляет lastAccess в памяти; запись без индекса
    // (кеш до N8) — регистрируем с реальным размером.
    // N-F2: запись индекса в Cache API — отложенная (таймер), не на каждый read.
    try {
      final index = await _loadIndex(cache);
      if (index.entryOf(url) == null) {
        index.recordWrite(url, bytes.length);
      } else {
        index.touch(url);
      }
      _scheduleIndexSave();
    } catch (_) {
      // индекс битый — не мешаем чтению.
    }
    return bytes;
  }


  @override
  Future<void> write(String url, Uint8List bytes) async {
    final cache = await _open();
    await cache.put(url, bytes);
    final index = await _loadIndex(cache);
    index.recordWrite(url, bytes.length);
    await _saveIndexNow();
    await _enforceCap(cache, index, protectUrl: url);
  }


  @override
  Future<bool> has(String url) async =>
      await (await _open()).match(url) != null;


  @override
  Future<String?> cachedFilePath(String url) async => null;


  @override
  Future<bool> delete(String url) async {
    try {
      final cache = await _open();
      final existed = await cache.delete(url);
      final index = await _loadIndex(cache);
      index.remove(url);
      _scheduleIndexSave();
      return existed;
    } catch (_) {
      return false;
    }
  }


  @override
  Future<List<PackAudioCacheEntry>> entries() async {
    final cache = await _open();
    return (await _loadIndex(cache)).entries();
  }


  @override
  Future<int> clearAll() async {
    final count = (await entries()).length;
    await _caches.deleteCache(cacheName);
    _indexSaveTimer?.cancel();
    _indexSaveTimer = null;
    // N7-A4: clearAll оставляет в кешe tombstone (_clearedAt) — иначе
    // отложенный save другой вкладки «воскресил» бы удалённые записи.
    _index = PackAudioCacheIndex()..clear();
    await _saveIndexNow();
    return count;
  }
}
