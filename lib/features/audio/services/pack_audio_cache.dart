/// Локальный кеш mp3 языкового пакета (audio-store), keyed by
/// абсолютному URL файла.
///
/// Пак несёт только метаданные и URL — mp3 не входят ни в бандл, ни в
/// кеш языкового пака, а скачиваются по требованию при первом
/// воспроизведении (S4: офлайн-first для второго языка). Web — Cache
/// API (кеш `pack-audio`), native — файлы в documents dir.
///
/// N8: кеш ограничен по размеру (LRU-eviction) и чистится по локали
/// при инвалидации/замене её языкового пака — см. [urlsToEvictForCap],
/// [urlBelongsToPackLocale], [PackAudioCacheStorage.entries]/[delete].
library;

export 'pack_audio_cache_io.dart'
    if (dart.library.js_interop) 'pack_audio_cache_web.dart';


import 'dart:typed_data';

import '../../../core/utils/logger.dart';


/// Дефолтный потолок кеша аудио пака: 256 МБ. Переопределяется
/// параметром конструктора хранилища (тесты).
const int kDefaultPackAudioCacheMaxBytes = 256 * 1024 * 1024;


/// Одна запись кеша аудио пака для LRU-политики (N8).
class PackAudioCacheEntry {

  const PackAudioCacheEntry({
    required this.url,
    required this.sizeBytes,
    required this.lastAccessMs,
  });


  final String url;


  /// Размер закешированных байтов.
  final int sizeBytes;


  /// Момент последнего чтения (мс от эпохи) — LRU.
  final int lastAccessMs;
}


/// Чистая LRU-политика (N8): при превышении [maxBytes] возвращает URL,
/// которые надо удалить — по возрастанию lastAccess, пока суммарный
/// размер не станет <= maxBytes.
///
/// N-F3: [protectUrl] — запись, которую только что записали в текущей
/// операции; она исключается из кандидатов на выселение явно, а не по
/// надежде на свежий lastAccess (при равных миллисекундах порядок
/// сортировки не определён).
List<String> urlsToEvictForCap(
  List<PackAudioCacheEntry> entries,
  int maxBytes, {
  String? protectUrl,
}) {
  var total = 0;
  for (final e in entries) {
    total += e.sizeBytes;
  }
  if (total <= maxBytes) return const [];
  final sorted = [...entries]
    ..sort((a, b) => a.lastAccessMs.compareTo(b.lastAccessMs));
  final evict = <String>[];
  for (final e in sorted) {
    if (total <= maxBytes) break;
    if (e.url == protectUrl) continue;
    evict.add(e.url);
    total -= e.sizeBytes;
  }
  return evict;
}


/// Признак, что абсолютный URL аудио принадлежит языковому паку
/// [packLocale] (N8): путь audio-store имеет вид
/// `<audioBase>/<locale>/<region>/…`, поэтому сегмент пути, равный
/// локали пака ('en-US'), — надёжный маркер.
bool urlBelongsToPackLocale(String url, String packLocale) {
  try {
    return Uri.parse(url).pathSegments.contains(packLocale);
  } catch (_) {
    return url.contains('/$packLocale/');
  }
}


/// Хранилище байтов удалённых аудиофайлов.
abstract class PackAudioCacheStorage {

  /// Байты файла из кеша или null, если файл ещё не скачан.
  Future<Uint8List?> read(String url);

  Future<void> write(String url, Uint8List bytes);


  Future<bool> has(String url);


  /// Путь к локальному файлу кеша (native, для офлайн-воспроизведения
  /// через file-URI) или null (web — воспроизведение идёт из байтов
  /// через blob URL).
  Future<String?> cachedFilePath(String url);


  /// N8: удаляет запись по URL (true, если была).
  Future<bool> delete(String url);


  /// N8: все записи кеша (для LRU-eviction и purge по локали пака).
  Future<List<PackAudioCacheEntry>> entries();


  /// N8: удаляет все записи. Возвращает число удалённых.
  Future<int> clearAll();


  /// O2 (аудит 7): сбрасывает отложенную запись LRU-индекса на диск
  /// (пауза/закрытие приложения, тесты). По умолчанию — no-op.
  Future<void> flushIndex() async {}
}


/// O2 (аудит 7): реестр живых хранилищ кеша (weak — не течёт памятью):
/// нужен, чтобы при паузе/закрытии приложения сбросить ВСЕ отложенные
/// записи LRU-индексов, а не только последнего созданного инстанса.
final List<WeakReference<PackAudioCacheStorage>> _liveStorages = [];


void registerPackAudioCacheStorage(PackAudioCacheStorage storage) {
  _liveStorages.add(WeakReference(storage));
}


/// O2 (аудит 7): сбросить отложенные записи LRU-индексов всех живых
/// хранилищ кеша аудио. Иначе kill приложения теряет все LRU-touch'и
/// после последнего сохранения.
Future<void> flushAllPendingPackAudioIndexes() async {
  for (final ref in List.of(_liveStorages)) {
    final storage = ref.target;
    if (storage == null) continue;
    try {
      await storage.flushIndex();
    } catch (_) {
      // best-effort: флаш не роняет приложение.
    }
  }
}


/// O2 (аудит 7): счётчик неудачных записей LRU-индекса. Запись индекса
/// не роняет работу кеша, но глушить её совсем нельзя — ошибка должна
/// быть видна в логах и метрике.
int packAudioIndexWriteFailures = 0;


void notePackAudioIndexWriteFailure(Object error) {
  packAudioIndexWriteFailures++;
  AppLogger.error(
    '[PackAudioCache] не удалось записать LRU-индекс (счётчик: $packAudioIndexWriteFailures)',
    error: error,
  );
}
