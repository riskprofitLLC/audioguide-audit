import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/logger.dart';
import 'pack_audio_cache.dart';
import 'pack_audio_cache_index.dart';


/// Фабрика хранилища кеша аудио пака (платформенная).
PackAudioCacheStorage createPackAudioCacheStorage() =>
    PackAudioCacheStorageIo();


/// Native: файлы в `<documents>/pack_audio/<sha256(url)>.mp3` —
/// имя файла — хеш URL, коллизий и недопустимых символов нет.
///
/// N8: рядом лежит `index.json` (url → size/lastAccess) — по нему LRU:
/// [read] обновляет lastAccess, [write] после записи гонит eviction до
/// потолка [maxBytes] (по умолчанию [kDefaultPackAudioCacheMaxBytes]).
///
/// N-F2: индекс живёт в памяти и читается с диска один раз за сессию;
/// LRU-touch на [read] НЕ переписывает index.json каждый раз (на каталоге
/// из тысяч файлов полный цикл read→parse→write с fsync на каждый hit
/// давал ~17 мс I/O на чтение) — запись откладывается таймером
/// ([_indexFlushDelay]), а [write]/[clearAll] сохраняют индекс сразу.
final class PackAudioCacheStorageIo implements PackAudioCacheStorage {

  PackAudioCacheStorageIo({
    int maxBytes = kDefaultPackAudioCacheMaxBytes,
    Duration indexFlushDelay = const Duration(seconds: 2),
  })  : _maxBytes = maxBytes,
        _indexFlushDelay = indexFlushDelay {
    // O2: реестр живых инстансов — для флаша отложенных индексов по lifecycle.
    registerPackAudioCacheStorage(this);
  }


  final int _maxBytes;


  /// Задержка отложенной записи индекса после LRU-touch (N-F2).
  final Duration _indexFlushDelay;


  /// In-memory индекс (N-F2): загружается с диска один раз, далее все
  /// мутации — в памяти, на диск — по таймеру или явно.
  PackAudioCacheIndex? _index;


  Timer? _indexSaveTimer;


  /// F2 (аудит 6): временные копии вне LRU-индекса — url → путь во
  /// временном каталоге. Туда уходят байты, когда запись в сам кеш
  /// не удалась (ENOSPC/quota/недоступный documents dir): плеер играет
  /// их по file-URI, а LRU-индекс о них не знает (OS чистит temp сам).
  final Map<String, String> _tempPaths = {};

  Future<Directory> _root() async {
    final root = await getApplicationDocumentsDirectory();
    return Directory('${root.path}/pack_audio');
  }


  Future<String> _path(String url) async {
    final root = await _root();
    final name = sha256.convert(utf8.encode(url)).toString();
    return '${root.path}/$name.mp3';
  }


  Future<File> _indexFile() async => File('${(await _root()).path}/index.json');


  /// F1 (аудит 6): всегда читает index.json с диска (без memory-кеша) —
  /// нужен для merge-on-save: чужие записи, появившиеся после загрузки
  /// нашего снимка, не должны затираться.
  Future<PackAudioCacheIndex> _readIndexFromDisk() async {
    try {
      final file = await _indexFile();
      if (!file.existsSync()) return PackAudioCacheIndex();
      final decoded = jsonDecode(utf8.decode(await file.readAsBytes()));
      return decoded is Map
          ? PackAudioCacheIndex.fromJson(
              decoded.map((k, v) => MapEntry(k as String, v as Object)),
            )
          : PackAudioCacheIndex();
    } catch (_) {
      return PackAudioCacheIndex();
    }
  }


  Future<PackAudioCacheIndex> _loadIndex() async {
    final cached = _index;
    if (cached != null) return cached;
    _index = await _readIndexFromDisk();
    return _index!;
  }


  Future<void> _saveIndex(PackAudioCacheIndex index) async {
    final root = await _root();
    await root.create(recursive: true);
    await File('${root.path}/index.json')
        .writeAsString(jsonEncode(index.toJson()), flush: true);
  }


  /// F1 (аудит 6): сохранение со слиянием — перед записью перечитываем
  /// индекс с диска и объединяем (максимум lastAccessMs), чтобы запись
  /// другого инстанса (вторая вкладка web, другой процесс) не затиралась.
  Future<void> _saveIndexMerged() async {
    final index = await _loadIndex();
    final disk = await _readIndexFromDisk();
    index.mergeFrom(disk);
    await _saveIndex(index);
  }


  /// N-F2: отложенная запись индекса — не чаще одного раза за
  /// [_indexFlushDelay] после серии LRU-touch'ей.
  void _scheduleIndexSave() {
    if (_index == null) return;
    _indexSaveTimer?.cancel();
    _indexSaveTimer = Timer(_indexFlushDelay, () {
      _indexSaveTimer = null;
      // O2: ошибку записи индекса не глушим — лог + счётчик.
      unawaited(_saveIndexMerged().catchError(notePackAudioIndexWriteFailure));
    });
  }


  /// Немедленная запись индекса (запись файла/очистка — редкие операции).
  Future<void> _saveIndexNow() async {
    _indexSaveTimer?.cancel();
    _indexSaveTimer = null;
    if (_index == null) return;
    try {
      await _saveIndexMerged();
    } catch (error) {
      // O2: индекс битый на диске — не мешаем работе кеша, но считаем.
      notePackAudioIndexWriteFailure(error);
    }
  }


  /// Сбрасывает отложенную запись индекса на диск (O2: пауза/закрытие
  /// приложения через [flushAllPendingPackAudioIndexes], тесты).
  @override
  Future<void> flushIndex() => _saveIndexNow();


  /// Закрытие хранилища: отменяет отложенную запись и синхронно
  /// сбрасывает индекс на диск, если были несохранённые изменения.
  Future<void> dispose() => flushIndex();


  /// N8: после записи гонит LRU-eviction до потолка. Ошибки eviction
  /// не роняют запись — кеш best-effort (как и запись вообще, L7).
  /// N-F3: [protectUrl] — только что записанный файл — не кандидат на выселение.
  Future<void> _enforceCap(PackAudioCacheIndex index, {String? protectUrl}) async {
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
    final file = File(await _path(url));
    if (!file.existsSync()) return null;
    // LRU: чтение обновляет lastAccess в памяти; файл без записи в
    // индексе (кеш до N8) — регистрируем с реальным размером.
    // N-F2: запись индекса на диск — отложенная (таймер), не на каждый read.
    try {
      final index = await _loadIndex();
      if (index.entryOf(url) == null) {
        index.recordWrite(url, file.lengthSync());
      } else {
        index.touch(url);
      }
      _scheduleIndexSave();
    } catch (_) {
      // индекс битый — не мешаем чтению.
    }
    return file.readAsBytes();
  }


  /// F2 (аудит 6): запись в LRU-кеш — best-effort (политика L7): при
  /// сбое (ENOSPC, quota, недоступный каталог) исключение НЕ бросаем —
  /// байты уже в руках у плеера, partial-файл зачищаем, а байты кладём
  /// во временную копию вне индекса (см. [_writeTempCopy]).
  @override
  Future<void> write(String url, Uint8List bytes) async {
    try {
      final file = File(await _path(url));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      final index = await _loadIndex();
      index.recordWrite(url, bytes.length);
      await _saveIndexNow();
      await _enforceCap(index, protectUrl: url);
    } catch (error) {
      AppLogger.error(
        '[PackAudioCache] запись в кеш не удалась, временная копия вне LRU: $url',
        error: error,
      );
      await _cleanupPartial(url);
      await _writeTempCopy(url, bytes);
    }
  }


  /// F2: зачищает partial-файл и запись индекса после сорванной записи —
  /// иначе existsSync() видел бы обрезанный mp3.
  Future<void> _cleanupPartial(String url) async {
    try {
      final file = File(await _path(url));
      if (file.existsSync()) await file.delete();
    } catch (_) {
      // best-effort
    }
    try {
      final index = await _loadIndex();
      index.remove(url);
      _scheduleIndexSave();
    } catch (_) {
      // best-effort
    }
  }


  /// F2: временная копия вне LRU-индекса (кеш недоступен при записи).
  Future<void> _writeTempCopy(String url, Uint8List bytes) async {
    try {
      final tempRoot = await getTemporaryDirectory();
      final dir = Directory('${tempRoot.path}/pack_audio_tmp');
      await dir.create(recursive: true);
      final name = sha256.convert(utf8.encode(url)).toString();
      final file = File('${dir.path}/$name.mp3');
      await file.writeAsBytes(bytes, flush: true);
      _tempPaths[url] = file.path;
    } catch (error) {
      AppLogger.error(
        '[PackAudioCache] временная копия не записалась: $url',
        error: error,
      );
    }
  }


  @override
  Future<bool> has(String url) async =>
      File(await _path(url)).existsSync();


  @override
  Future<String?> cachedFilePath(String url) async {
    final path = await _path(url);
    if (File(path).existsSync()) return path;
    // F2: фолбэк на временную копию вне индекса (кеш был недоступен).
    final temp = _tempPaths[url];
    if (temp != null && File(temp).existsSync()) return temp;
    return null;
  }


  @override
  Future<bool> delete(String url) async {
    try {
      final file = File(await _path(url));
      final existed = file.existsSync();
      if (existed) await file.delete();
      final index = await _loadIndex();
      index.remove(url);
      _scheduleIndexSave();
      // F2: временная копия вне индекса удаляется вместе с записью.
      final temp = _tempPaths.remove(url);
      if (temp != null) {
        try {
          await File(temp).delete();
        } catch (_) {
          // best-effort
        }
      }
      return existed;
    } catch (_) {
      return false;
    }
  }


  @override
  Future<List<PackAudioCacheEntry>> entries() async =>
      (await _loadIndex()).entries();


  @override
  Future<int> clearAll() async {
    final root = await _root();
    // F2: временные копии вне индекса чистим вместе со всем кешем.
    final tempCount = _tempPaths.length;
    _tempPaths.clear();
    try {
      final tempRoot = await getTemporaryDirectory();
      final tempDir = Directory('${tempRoot.path}/pack_audio_tmp');
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    } catch (_) {
      // best-effort
    }
    final count = (await _loadIndex()).entries().length;
    if (root.existsSync()) {
      await root.delete(recursive: true);
    }
    _indexSaveTimer?.cancel();
    _indexSaveTimer = null;
    // N7-A4: clearAll оставляет на диске tombstone (_clearedAt) — иначе
    // отложенный save другого инстанса «воскресил» бы удалённые записи
    // (union-only мерж удаления не видел).
    _index = PackAudioCacheIndex()..clear();
    await _saveIndexNow();
    return count + tempCount;
  }
}
