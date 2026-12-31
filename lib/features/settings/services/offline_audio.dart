/// Скачивание всего аудио для офлайна (TASK E1).
///
/// Собирает URL всех файлов предложений всех локаций каталога
/// (через poisFamily — точки уже обогащены БД, поэтому URL ведут в
/// audio-store) и скачивает их в кеш пака с ограничением параллелизма.
library;

import '../../../features/audio/services/pack_audio_fetcher.dart';
import '../../../features/poi/models/poi.dart';
import '../../../features/content/models/region_catalog.dart';

/// Собирает URL всех аудиофайлов предложений по всем локациям.
/// Локация, которая не загрузилась, пропускается (остальные качаются).
/// [loadPois] — загрузчик точек локации (в приложении — poisFamily).
Future<List<String>> collectAllAudioUrls(
  Future<List<Poi>> Function(String locationId) loadPois,
) async {
  final urls = <String>[];
  for (final locationId in kLocationIds) {
    try {
      final pois = await loadPois(locationId);
      for (final poi in pois) {
        urls.addAll(poi.sentenceAssetPaths(locationId));
      }
    } catch (_) {
      // Локация недоступна (нет сети/БД) — пропускаем.
    }
  }
  return urls;
}

/// Сколько файлов из [urls] уже лежит в кеше.
Future<int> countCached(
  List<String> urls, {
  PackAudioFetcher? fetcher,
}) async {
  final f = fetcher ?? packAudioFetcher;
  var cached = 0;
  for (final url in urls) {
    if (await f.isCached(url)) cached++;
  }
  return cached;
}

/// Результат массового скачивания.
class OfflineDownloadResult {
  const OfflineDownloadResult({
    required this.total,
    required this.downloaded,
    required this.failed,
    required this.cancelled,
  });

  final int total;
  final int downloaded;
  final int failed;
  final bool cancelled;
}

/// Скачивает [urls] в кеш пака. [onProgress] зовётся после каждого файла:
/// (done, total, failed) — done включает и неудачные, failed — сколько из них
/// не скачалось (UI не должен показывать их как «обработанные успешно»).
/// Отмена — через [cancel]; уже скачанные файлы остаются в кеше.
class OfflineAudioDownloader {
  bool _cancelled = false;

  /// Отменена ли загрузка (для фазы сбора URL до старта run()).
  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  Future<OfflineDownloadResult> run(
    List<String> urls, {
    void Function(int done, int total, int failed)? onProgress,
    int concurrency = 3,
    PackAudioFetcher? fetcher,
  }) async {
    final f = fetcher ?? packAudioFetcher;
    var done = 0;
    var failed = 0;
    final queue = List<String>.from(urls);

    Future<void> worker() async {
      while (queue.isNotEmpty && !_cancelled) {
        final url = queue.removeLast();
        try {
          final bytes = await f.ensureCached(url);
          if (bytes == null) failed++;
        } catch (_) {
          // Файл не скачался — считаем неудачным, идём дальше.
          failed++;
        }
        done++;
        onProgress?.call(done, urls.length, failed);
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency; i++) worker(),
    ]);

    return OfflineDownloadResult(
      total: urls.length,
      downloaded: done - failed,
      failed: failed,
      cancelled: _cancelled,
    );
  }
}
