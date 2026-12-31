import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/utils/logger.dart';
import 'mp3_duration.dart';
import 'pack_audio_cache.dart';


/// Глобальный fetcher аудио языкового пакета (используется гейтвеем
/// и подсчётом длительностей по умолчанию).
final PackAudioFetcher packAudioFetcher = PackAudioFetcher();


/// Скачивает mp3 языкового пакета по требованию и кладёт в локальный
/// кеш, keyed by абсолютному URL (S4: офлайн-first для второго языка).
///
/// Повторные вызовы для одного URL дедупlicируются — в сети один
/// запрос. При обрыве сети и отсутствии файла в кеше возвращает null
/// (плеер покажет «Не удалось воспроизвести аудио»).
class PackAudioFetcher {

  PackAudioFetcher({
    PackAudioCacheStorage? storage,
    http.Client? client,
  })  : _storage = storage ?? createPackAudioCacheStorage(),
        _client = client ?? http.Client();


  final PackAudioCacheStorage _storage;

  final http.Client _client;

  /// Запросы в полёте: один скачиваемый URL — один сетевой запрос.
  final Map<String, Future<Uint8List?>> _inFlight = {};

  int _activeFetches = 0;

  /// Идёт ли сейчас скачка удалённого аудио — для UI («Загрузка аудио…»).
  final ValueNotifier<bool> fetchingListenable = ValueNotifier(false);


  /// Байты из кеша без сети или null.
  Future<Uint8List?> readCached(String url) async {
    try {
      return await _storage.read(url);
    } catch (_) {
      // Хранилище недоступно (http-origin, квота) — считаем промахом.
      return null;
    }
  }

  /// Есть ли файл в кеше (без чтения байтов).
  Future<bool> isCached(String url) async {
    try {
      return await _storage.has(url);
    } catch (_) {
      // Хранилище недоступно — файла в кеше нет.
      return false;
    }
  }


  /// N8: чистит кеш аудио пака локали [packLocale] (все URL, чей путь
  /// содержит сегмент локали — см. [urlBelongsToPackLocale]). Зовётся при
  /// инвалидации/замене языкового пака: URL могут совпадать, а байты
  /// сменились — старые mp3 в кеше иначе остались бы навсегда.
  /// Возвращает число удалённых записей; ошибки — best-effort (лог).
  Future<int> purgeLocaleAudio(String packLocale) async {
    try {
      final all = await _storage.entries();
      var removed = 0;
      for (final entry in all) {
        if (!urlBelongsToPackLocale(entry.url, packLocale)) continue;
        if (await _storage.delete(entry.url)) removed++;
      }
      if (removed > 0) {
        AppLogger.info(
          '[PackAudio] purge локали $packLocale: удалено $removed аудиофайлов',
        );
      }
      return removed;
    } catch (error) {
      AppLogger.error(
        '[PackAudio] purge локали $packLocale не удался',
        error: error,
      );
      return 0;
    }
  }


  /// Байты файла: из кеша, иначе скачка + запись в кеш.
  Future<Uint8List?> ensureCached(String url) async {
    // L7 аудита: чтение кеша вне try роняло весь вызов — на web в
    // небезопасном контексте (http) window.caches отсутствует (TypeError),
    // на native при сбое хранилища — исключение. Оба случая считаем
    // промахом кеша и идём в сеть.
    Uint8List? cached;
    try {
      cached = await _storage.read(url);
    } catch (error) {
      AppLogger.error(
        '[PackAudio] чтение кеша не удалось, пробуем сеть: $url',
        error: error,
      );
      cached = null;
    }
    if (cached != null) return cached;

    final flight = _inFlight[url];
    if (flight != null) return flight;

    final future = _download(url);
    _inFlight[url] = future;
    _activeFetches++;
    fetchingListenable.value = true;
    try {
      final result = await future;
      return result;
    } finally {
      unawaited(_inFlight.remove(url));
      _activeFetches--;
      if (_activeFetches == 0) {
        fetchingListenable.value = false;
      }
    }
  }


  /// N4: скачка с валидацией ответа. Caddy отдаёт SPA-fallback index.html
  /// (200, text/html) на любой отсутствующий путь — такой ответ нельзя
  /// принимать за mp3 и писать в кеш (иначе кеш отравлен навсегда).
  /// Проверяем content-type и magic-байты (ID3 / синк MPEG-кадра);
  /// при несовпадении — одна повторная попытка, затем null (следующий
  /// ensureCached попробует снова, кеш не тронут). Не-200 ответы
  /// тоже ретраятся один раз (транзиентные 5xx/сеть), кроме 404/410 —
  /// файл точно отсутствует, повтор бессмысленен.
  Future<Uint8List?> _download(String url) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _client.get(Uri.parse(url));
        if (response.statusCode != 200) {
          AppLogger.warning(
            '[PackAudio] $url → HTTP ${response.statusCode}'
            '${attempt == 0 ? ', повтор' : ''}',
          );
          // 404/410 — файла нет, ретрай бессмысленен.
          if (response.statusCode == 404 || response.statusCode == 410) {
            return null;
          }
          continue;
        }
        final bytes = response.bodyBytes;
        if (!_isValidAudioResponse(response.headers, bytes)) {
          AppLogger.warning(
            '[PackAudio] $url: ответ не похож на mp3 '
            '(content-type=${response.headers['content-type']}, '
            'first=${bytes.isEmpty ? 'empty' : '0x${bytes[0].toRadixString(16)}'}), '
            'в кеш не пишем',
          );
          continue;
        }
        // L7: запись в кеш необязательна для воспроизведения — при
        // переполнении хранилища (quota Cache API / ENOSPC) байты всё
        // равно отдаём плееру, иначе скачанное теряется и трек не
        // играет вовсе.
        try {
          await _storage.write(url, bytes);
        } catch (error) {
          AppLogger.error(
            '[PackAudio] не удалось записать в кеш, играем без кеша: $url',
            error: error,
          );
        }
        return bytes;
      } catch (error) {
        AppLogger.warning(
          '[PackAudio] $url: сетевая ошибка'
          '${attempt == 0 ? ', повтор' : ''}: $error',
        );
        continue;
      }
    }
    return null;
  }



  /// Content-type audio/* (или octet-stream) И magic-байты mp3.
  static bool _isValidAudioResponse(
    Map<String, String> headers,
    Uint8List bytes,
  ) {
    final contentType = (headers['content-type'] ?? '').toLowerCase();
    if (contentType.isNotEmpty &&
        !contentType.startsWith('audio/') &&
        contentType != 'application/octet-stream') {
      return false;
    }
    return looksLikeMp3Bytes(bytes);
  }
}
