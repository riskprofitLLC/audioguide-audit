import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/app_constants.dart';
import '../../../core/services/test_run_env.dart';
import '../../../core/utils/logger.dart';
import '../../audio/services/pack_audio_fetcher.dart';
import '../../settings/providers/locale_provider.dart';
import '../../settings/services/app_settings.dart';
import '../models/lang_pack.dart';
import 'lang_pack_storage.dart';


/// Абстракция HTTP-клиента загрузки паков — в тестах подменяется фейком.
abstract class LangPackHttpClient {

  /// Байты ресурса; бросает исключение при любой ошибке сети/статуса.
  Future<Uint8List> get(Uri url);
}


/// M2: клиент, который вдобавок отдаёт content-length ответа — для
/// байтового прогресса скачки пака. Реализует только [HttpLangPackClient];
/// фейковые клиенты в тестах его не реализуют — тогда content-length
/// считается равным длине полученных байтов.
abstract class LangPackHttpMetaClient implements LangPackHttpClient {

  Future<({Uint8List bytes, int? contentLength})> getWithMeta(Uri url);
}


/// Реальный клиент на package:http. Манифест запрашиваем с
/// `Cache-Control: no-cache`, чтобы обновления пака не залипали
/// в эвристическом кешере браузера.
final class HttpLangPackClient implements LangPackHttpMetaClient {

  HttpLangPackClient({http.Client? client}) : _client = client ?? http.Client();


  final http.Client _client;

  void close() => _client.close();


  @override
  Future<Uint8List> get(Uri url) async {
    final response = await _client.get(
      url,
      headers: const {'Cache-Control': 'no-cache'},
    );
    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode} для $url');
    }
    return response.bodyBytes;
  }


  @override
  Future<({Uint8List bytes, int? contentLength})> getWithMeta(Uri url) async {
    final response = await _client.get(
      url,
      headers: const {'Cache-Control': 'no-cache'},
    );
    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode} для $url');
    }
    return (bytes: response.bodyBytes, contentLength: response.contentLength);
  }
}


/// Сервис скачки и локального кеша языковых контент-паков.
///
/// Offline-first: если пак уже скачан (есть в индексе AppSettings и
/// байты в [LangPackStorage]), он используется без сети. Скачка —
/// явная ([downloadPack]), свитчер языка (следующая задача) зовёт её
/// при выборе языка; репозиторий контента переключается на пак только
/// когда он скачан (см. activePackProvider).
final class LangPackService {

  LangPackService({
    LangPackHttpClient? httpClient,
    LangPackStorage? storage,
    String? baseUrl,
    String? Function(String key)? readSetting,
    void Function(String key, String value)? writeSetting,
    void Function(String key)? removeSetting,
  })  : _http = httpClient ?? HttpLangPackClient(),
        _storage = storage ?? createLangPackStorage(),
        _baseUrl = baseUrl ?? LangPackService.defaultLangPackBaseUrl(),
        _readSetting = readSetting ?? AppSettings().read,
        _writeSetting = writeSetting ?? AppSettings().write,
        _removeSetting = removeSetting ?? AppSettings().remove;


  /// Единственный персистнутый источник правды о скачанных паках (M1):
  /// `{packLocale: digest}`. Зеркало `lang_packs_cached` больше НЕ пишется —
  /// коды языков выводятся из этого индекса при чтении (см. [_cachedCodes]).
  static const indexKey = 'lang_packs';


  final LangPackHttpClient _http;


  final LangPackStorage _storage;


  final String _baseUrl;


  final String? Function(String key) _readSetting;


  final void Function(String key, String value) _writeSetting;


  final void Function(String key) _removeSetting;


  /// In-memory кеш разобранного индекса (M6): JSON из AppSettings парсится
  /// один раз за сессию, а не на каждый вызов [downloadedPacks]/[isDownloaded]
  /// (горячий синхронный путь activePackLocaleProvider и свитчера языка).
  Map<String, String>? _indexCache;


  /// In-memory кеш разобранных манифестов по локали пака (M6): чтение
  /// manifest.json с диска + парсинг — один раз на digest; сбрасывается
  /// при любой записи/инвалидации индекса ([_setIndex]/[_removeFromIndex]).
  final Map<String, LangPackManifest> _manifestCache = {};


  /// M6: файлы, чья sha256 уже сверена с манифестом в этой сессии —
  /// ключ `'<locale>:<digest>:<relPath>'`. Горячий путь холодного старта
  /// (poisFamily, поиск, оверлеи карты) читает один и тот же файл локации
  /// много раз, и пересчёт sha256 всего файла на каждом чтении — лишний;
  /// внутри сессии файлы пака не меняются (коммит атомарный), поэтому
  /// результат сверки кешируется. Сбрасывается при смене digest/инвалидации.
  final Set<String> _verifiedFiles = {};


  bool _legacyKeyMigrated = false;


  /// N8: хук «пак локали инвалидирован/заменён» — чистит кеш скачанного
  /// аудио этой локали (URL совпадают между версиями пака, байты — нет).
  /// Значение по умолчанию — в [langPackServiceProvider]; в тестах можно
  /// подменить своим.
  void Function(String packLocale)? onPackAudioInvalidated;


  /// N8: purge кеша аудио пака (best-effort, не роняет инвалидацию пака).
  void _purgePackAudio(String packLocale) {
    final hook = onPackAudioInvalidated;
    if (hook == null) return;
    try {
      hook(packLocale);
    } catch (error) {
      AppLogger.error(
        '[LangPack] purge аудио пака $packLocale не удался',
        error: error,
      );
    }
  }


  /// Закрывает HTTP-клиент сервиса (dispose провайдера).
  void dispose() {
    final httpClient = _http;
    if (httpClient is HttpLangPackClient) httpClient.close();
  }


  String packBaseUrl(String packLocale) => '$_baseUrl/packs/$packLocale';


  /// Staging-имя локали для скачки (S3): '$packLocale.staging'.
  /// В него пишутся все файлы новой версии; в основной кеш они попадают
  /// одним атомарным свопом (см. [_commitStaging]).
  static String stagingLocaleFor(String packLocale) => '$packLocale.staging';


/// Базовый URL контент-паков по умолчанию.
///
/// На web — same-origin: origin страницы + путь приложения из
/// [AppConstants.webAppUrl] (`/audioguide`). Абсолютный webAppUrl
/// давал бы кросс-доменный запрос при локальной отладке
/// (http://127.0.0.1:8092 → ednar.duckdns.org) — браузер режет его
/// по CORS, pack не скачивался и локаль не применялась. На native —
/// абсолютный webAppUrl.
static String defaultLangPackBaseUrl() {
  if (kIsWeb) {
    return LangPackService.webPackBaseUrl(
      Uri.base,
      Uri.parse(AppConstants.webAppUrl).path,
    );
  }
  // V1 audit-code2: под flutter test база пустая — прогон не уходит на
  // боевой хост за манифестом пака.
  if (runningUnderFlutterTest) return '';
  return AppConstants.webAppUrl;
}


/// Same-origin база паков на web: origin текущей страницы + путь
/// приложения (`/audioguide`). Чистая — тестируется без браузера.
static String webPackBaseUrl(Uri pageBase, String appPath) =>
    pageBase.resolve(appPath).toString();


  /// Индекс скачанных паков: `{packLocale: digest}`. Возвращает копию
  /// in-memory кеша (M6) — внешний код не может его испортить.
  Map<String, String> downloadedPacks() => Map.of(_loadIndex());


  Map<String, String> _loadIndex() {
    var cache = _indexCache;
    if (cache == null) {
      cache = _parseIndex(_readSetting(indexKey));
      _indexCache = cache;
      _migrateLegacyCachedKey();
    }
    return cache;
  }


  static Map<String, String> _parseIndex(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k as String, v as String));
    } catch (_) {
      // Битый индекс пака — считаем пустым.
      return {};
    }
  }


  /// Миграция M1: старый ключ зеркала `lang_packs_cached` один раз вычищается
  /// при первой загрузке индекса — он больше не читается и не пишется.
  /// Установки, где остался только старый ключ (без digest'ов), не ломают
  /// старт: индекс пуст, паки считаются нескачанными и предлагаются к
  /// повторной скачке (readCachedManifest всё равно инвалидировал бы их
  /// по несовпадению digest).
  void _migrateLegacyCachedKey() {
    if (_legacyKeyMigrated) return;
    _legacyKeyMigrated = true;
    final legacy = _readSetting(langPacksCachedKey);
    if (legacy != null && legacy.isNotEmpty) {
      _removeSetting(langPacksCachedKey);
    }
  }


  /// Коды языков UI с локальным паком — ВЫВОДЯТСЯ из индекса (M1), не хранятся
  /// отдельным ключом.
  Set<String> _cachedCodes() =>
      _loadIndex().keys.map((p) => p.split('-').first).toSet();


  bool isDownloaded(String packLocale) =>
      downloadedPacks().containsKey(packLocale);


  /// Помечает пак скачанным в индексе без сети (адаптер UI-слоя зовёт
  /// после успешной загрузки; digest сохраняется из текущего индекса).
  ///
  /// N2-latent: без известного digest помечать нечего — фиктивный digest
  /// ('manual') гарантированно расходился бы с digest манифеста при чтении
  /// (readCachedManifest) и ронял бы пак. Поэтому no-op.
  void markDownloaded(String packLocale, [String? digest]) {
    final known = digest ?? downloadedPacks()[packLocale];
    if (known == null) {
      AppLogger.warning(
        '[LangPack] markDownloaded($packLocale) без digest — no-op, '
        'фиктивный digest не пишем',
      );
      return;
    }
    _setIndex(packLocale, known);
  }


  void _setIndex(String packLocale, String digest) {
    final index = _loadIndex();
    index[packLocale] = digest;
    _writeSetting(indexKey, jsonEncode(index));
    // Digest мог смениться — кеш манифеста, верификаций и зеркало пересчитываем (M6/M1).
    _manifestCache.remove(packLocale);
    _dropVerifiedFiles(packLocale);
    _notifyCachedPacks(_cachedCodes());
  }


  void _removeFromIndex(String packLocale) {
    final index = _loadIndex();
    if (index.remove(packLocale) != null) {
      _writeSetting(indexKey, jsonEncode(index));
      _manifestCache.remove(packLocale);
      _dropVerifiedFiles(packLocale);
      _notifyCachedPacks(_cachedCodes());
    }
  }


  /// Сброс кеша верификаций файлов локали (при смене digest/инвалидации).
  void _dropVerifiedFiles(String packLocale) {
    _verifiedFiles.removeWhere((key) => key.startsWith('$packLocale:'));
  }


  /// Слушатели изменения набора закешированных паков (коды языков UI).
  /// [cachedLanguagePacksProvider] подписывается, чтобы зеркало оставалось
  /// синхронным с индексом сервиса — единственным источником правды (N2).
  final List<void Function(Set<String>)> _cachedPacksListeners = [];


  void addCachedPacksListener(void Function(Set<String>) listener) {
    _cachedPacksListeners.add(listener);
  }


  void removeCachedPacksListener(void Function(Set<String>) listener) {
    _cachedPacksListeners.remove(listener);
  }


  void _notifyCachedPacks(Set<String> codes) {
    for (final listener in List.of(_cachedPacksListeners)) {
      listener(codes);
    }
  }


  /// Байты + разобранный манифест пакета с сервера (всегда свежий, no-cache).
  Future<(Uint8List, LangPackManifest)> _fetchManifest(String packLocale) async {
    final bytes = await _http.get(Uri.parse('${packBaseUrl(packLocale)}/manifest.json'));
    return (bytes, LangPackManifest.fromJson(
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
    ));
  }


  /// Манифест из локального кеша или null, если пак не скачан/кеш битый.
  ///
  /// Сверяется digest манифеста с digest в индексе —
  /// рассинхрон (Cache API evicted, файлы удалены, ручная чистка)
  /// считается отсутствием пака: индекс инвалидируется через
  /// [invalidatePack], чтобы UI показал пак как missing и предложил
  /// повторную скачку (восстановление состояния, S2/S3).
  ///
  /// M6: разобранный манифест кешируется в памяти по локали и валидируется
  /// по digest индекса — повторные чтения (горячий путь readCachedFile из
  /// poisFamily/search/map overlays) не трогают диск и не парсят JSON.
  Future<LangPackManifest?> readCachedManifest(String packLocale) async {
    final digest = downloadedPacks()[packLocale];
    if (digest == null) return null;
    final cached = _manifestCache[packLocale];
    if (cached != null && cached.digest == digest) return cached;
    final bytes = await _storage.read(packLocale, 'manifest.json');
    LangPackManifest? manifest;
    if (bytes != null) {
      try {
        manifest = LangPackManifest.fromJson(
          jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
        );
      } catch (e) {
        AppLogger.warning('[LangPack] манифест $packLocale в кеше не разобран: $e');
        manifest = null;
      }
    }
    if (manifest == null || manifest.digest != digest) {
      invalidatePack(packLocale);
      return null;
    }
    _manifestCache[packLocale] = manifest;
    return manifest;
  }


  /// Байты файла пакета из локального кеша (только для скачанного пакета).
  ///
  /// S3: per-file проверка — sha256 файла сверяется с манифестом. Потерянный
  /// или частично перезаписанный файл (прерванная скачка старой версии)
  /// означает битый пак: возвращается null (фолбэк на бандл) и пак
  /// инвалидируется ([invalidatePack]) — дальше UI предложит re-download.
  Future<Uint8List?> readCachedFile(String packLocale, String relPath) async {
    if (!isDownloaded(packLocale)) return null;
    final manifest = await readCachedManifest(packLocale);
    if (manifest == null) return null;
    final bytes = await _storage.read(packLocale, relPath);
    if (bytes == null) {
      AppLogger.warning('[LangPack] $packLocale: потерян файл $relPath — пак инвалидирован');
      invalidatePack(packLocale);
      return null;
    }
    LangPackLocation? loc;
    for (final l in manifest.locations.values) {
      if (l.file == relPath) {
        loc = l;
        break;
      }
    }
    // M6: sha256 файла сверяется один раз на (файл, digest) за сессию —
    // результат кешируется в _verifiedFiles, повторные чтения не гоняют
    // хеш по всему файлу локации.
    final verifyKey = '$packLocale:${manifest.digest}:$relPath';
    if (loc != null && !_verifiedFiles.contains(verifyKey)) {
      if (sha256.convert(bytes).toString() != loc.sha256) {
        AppLogger.warning('[LangPack] $packLocale: sha256 не совпал для $relPath — пак инвалидирован');
        invalidatePack(packLocale);
        return null;
      }
      _verifiedFiles.add(verifyKey);
    }
    return bytes;
  }


  /// Признаёт пак отсутствующим: чистит индекс AppSettings и кеш хранилища.
  /// После этого isDownloaded=false — все потребители видят фолбэк на бандл,
  /// а UI свитчера языка показывает pack как missing (re-download prompt).
  void invalidatePack(String packLocale) {
    _removeFromIndex(packLocale);
    unawaited(_storage.clear(packLocale));
    // N8: стираем и скачанное аудио локали — иначе stale mp3 переживут
    // инвалидацию пака.
    _purgePackAudio(packLocale);
  }


  /// Скачивает пак: манифест → файлы локаций в staging (каждый сверяется по
  /// sha256 из манифеста) → атомарный коммит в основной кеш → индекс.
  /// Прерывание на любом шаге до коммита оставляет прежний пак рабочим
  /// (staging вычищается, rollback, S3). Если в кеше уже лежит манифест
  /// с ТЕМ ЖЕ digest — сеть не трогаем, возвращаем кеш.
  ///
  /// [onProgress] получает долю скачанных байтов (0..1) — по размерам
  /// файлов из манифеста (M2); у пакетов без поля `size` — фолбэк на
  /// долю загруженных файлов локаций.
  Future<LangPackManifest> downloadPack(
    String packLocale, {
    void Function(double progress)? onProgress,
  }) async {
    final (manifestBytes, manifest) = await _fetchManifest(packLocale);

    final cached = await readCachedManifest(packLocale);
    if (cached != null && cached.digest == manifest.digest) {
      AppLogger.info('[LangPack] $packLocale уже свежий в кеше (${manifest.digest})');
      return cached;
    }

    // S3: скачка идёт в staging-локаль — основной кеш и индекс не трогаются,
    // пока все файлы не скачаны и не сверены по sha256. Своп — один коммит,
    // индекс пишется последним (точка коммита). Любой сбой до коммита:
    // staging чистится, прежний рабочий пак остаётся на месте.
    final staging = stagingLocaleFor(packLocale);
    try {
      await _storage.clear(staging);
    } catch (e) {
      throw PackStorageException('не удалось очистить staging $staging', e);
    }
    final files = manifest.locations.values.toList()
      ..sort((a, b) => a.file.compareTo(b.file));
    final relPaths = [...files.map((f) => f.file), 'manifest.json'];
    var done = 0;
    // M2: байтовый прогресс — суммарный размер файлов по манифесту, если
    // у всех локаций есть поле size; иначе — прежний счётчик файлов.
    final totalBytes = files.every((f) => f.sizeBytes != null)
        ? files.fold<int>(0, (sum, f) => sum + f.sizeBytes!)
        : 0;
    var doneBytes = 0;
    try {
      for (final loc in files) {
        final url = Uri.parse('${packBaseUrl(packLocale)}/${loc.file}');
        // M2: content-length, если клиент его знает; иначе — длина байтов.
        final client = _http;
        final ({Uint8List bytes, int? contentLength}) meta =
            client is LangPackHttpMetaClient
                ? await client.getWithMeta(url)
                : (bytes: await client.get(url), contentLength: null);
        final bytes = meta.bytes;
        final actual = sha256.convert(bytes).toString();
        if (actual != loc.sha256) {
          throw LangPackDigestException(loc.file);
        }
        try {
          await _storage.write(staging, loc.file, bytes);
        } catch (e) {
          throw PackStorageException('не удалось сохранить ${loc.file}', e);
        }
        done++;
        doneBytes += meta.contentLength ?? bytes.length;
        if (totalBytes > 0) {
          onProgress?.call((doneBytes / totalBytes).clamp(0.0, 1.0));
        } else {
          onProgress?.call(files.isEmpty ? 1.0 : done / files.length);
        }
      }
      try {
      await _storage.write(staging, 'manifest.json', manifestBytes);
      } catch (e) {
        throw PackStorageException('не удалось сохранить manifest.json', e);
      }
      try {
        await _commitStaging(staging, packLocale, relPaths);
      } catch (e) {
        if (e is PackStorageException) rethrow;
        throw PackStorageException('не удалось зафиксировать пак $packLocale', e);
      }
    } catch (e) {
      try {
        await _storage.clear(staging);
      } catch (_) {
        // staging не вычистился — не маскируем исходную ошибку.
      }
      rethrow;
    }

    _setIndex(packLocale, manifest.digest);

    // N8: версия пака сменилась — стираем аудио прежней версии из кеша
    // (URL могут совпадать, байты изменились).
    _purgePackAudio(packLocale);

    AppLogger.info('[LangPack] $packLocale скачан: digest=${manifest.digest}, '
        'файлов=$done');
    return manifest;
  }


  /// Своп staging → основной кеш (S3). Если хранилище реализует
  /// [PackStorageCommitter] (native/web) — один атомарный коммит; иначе
  /// (фейки в тестах) — покомпонентное копирование через read/write.
  Future<void> _commitStaging(
    String staging,
    String packLocale,
    List<String> relPaths,
  ) async {
    final storage = _storage;
    final committer =
        storage is PackStorageCommitter ? storage as PackStorageCommitter : null;
    if (committer != null) {
      await committer.commit(staging, packLocale, relPaths);
      return;
    }
    for (final relPath in relPaths) {
      final bytes = await storage.read(staging, relPath);
      if (bytes != null) {
        await storage.write(packLocale, relPath, bytes);
      }
    }
    await storage.clear(staging);
  }
}


/// Сервис паков (в тестах — оверрайд с фейковым http/storage).
final langPackServiceProvider = Provider<LangPackService>((ref) {
  final service = LangPackService();
  // N8: при инвалидации/замене пака чистим кеш его аудио (audio-store).
  service.onPackAudioInvalidated = (packLocale) {
    unawaited(packAudioFetcher.purgeLocaleAudio(packLocale));
  };
  ref.onDispose(service.dispose);
  return service;
});


/// Маркер «запрос ушёл офлайн»: пробрасывается из адаптера UI, когда
/// [isOnlineNow] false — сеть при этом не дёргается вовсе (N20).
class LangPackOfflineException implements Exception {
  const LangPackOfflineException();
}


/// Классификация ошибки скачки как отсутствия сети (N20).
/// Без dart:io (файл web-достижим): по типам package:http/async и имени
/// runtime-типа — SocketException на native приходит как ClientException
/// или с именем типа 'SocketException'.
bool isOfflineError(Object e) {
  if (e is LangPackOfflineException) return true;
  if (e is http.ClientException) return true;
  if (e is TimeoutException) return true;
  final name = e.runtimeType.toString();
  return name == 'SocketException' || name == 'HandshakeException';
}


/// Локаль пакета для локали интерфейса: ru → ru-RU (бандл, пак не нужен),
/// en → en-US, tr → tr-TR, de → de-DE. null — для неподдержанных.
String? packLocaleForUiLocale(Locale uiLocale) {
  switch (uiLocale.languageCode) {
    case 'ru':
      return 'ru-RU';
    case 'en':
      return 'en-US';
    case 'tr':
      return 'tr-TR';
    case 'de':
      return 'de-DE';
    default:
      return null;
  }
}


/// LEGACY-ключ зеркала `lang_packs_cached` (список кодов через запятую).
/// M1: больше не читается и не пишется — единственный персистнутый источник
/// правды [LangPackService.indexKey]; сервис вычищает этот ключ при первой
/// загрузке индекса (миграция старых установок). Константа оставлена, чтобы
/// тесты могли чистить старый ключ из хранилища.
const langPacksCachedKey = 'lang_packs_cached';


/// Коды языков с локальным кешем пака. StateProvider — реактивный сигнал:
/// [activePackLocaleProvider] пересчитывается, когда пак докачался.
///
/// M1/N2: индекс сервиса ([LangPackService.downloadedPacks]) — единственный
/// персистнутый источник правды; этот список — его производное (выводится
/// при чтении, не хранится отдельным ключом). При любой мутации индекса
/// сервис рассылает новое значение слушателям, и зеркало синхронизируется
/// (invalidatePack → пак missing везде, не вечный Ready).
final StateProvider<Set<String>> cachedLanguagePacksProvider =
    StateProvider<Set<String>>((ref) {
  final service = ref.watch(langPackServiceProvider);

  Set<String> readMirror() => service
      .downloadedPacks()
      .keys
      .map((p) => p.split('-').first)
      .toSet();

  void syncFromService(Set<String> codes) {
    ref.read(cachedLanguagePacksProvider.notifier).state = codes;
  }

  service.addCachedPacksListener(syncFromService);
  ref.onDispose(() => service.removeCachedPacksListener(syncFromService));

  return readMirror();
});


/// Локаль скачанного пакета для текущей локали интерфейса или null
/// (ru / не скачан / неподдержана). СИНХРОННЫЙ гейт: потребители сначала
/// проверяют его, и только при непустом значении await'ят манифест —
/// без пакета поведение провайдеров не меняется (важно для FakeAsync-тестов).
final activePackLocaleProvider = Provider<String?>((ref) {
  final uiLocale = ref.watch(localeProvider);
  final packLocale = packLocaleForUiLocale(uiLocale);
  if (packLocale == null || packLocale == 'ru-RU') return null;
  // Реактивность на скачку пака: deep link ?lang=en применяет локаль ДО
  // готовности пака — без этого watch значение оставалось бы null навсегда.
  ref.watch(cachedLanguagePacksProvider);
  final service = ref.watch(langPackServiceProvider);
  return service.isDownloaded(packLocale) ? packLocale : null;
});


/// Манифест активного языкового пакета (только когда [activePackLocaleProvider]
/// непустой). Offline-first: чтение только из локального кеша, сеть не трогается.
final activePackProvider = FutureProvider<LangPackManifest?>((ref) async {
  final packLocale = ref.watch(activePackLocaleProvider);
  if (packLocale == null) return null;
  return ref.watch(langPackServiceProvider).readCachedManifest(packLocale);
});


/// Точки пакета для локации: poiId → запись, или null (нет пакета/локации).
final packPoisProvider =
    FutureProvider.family<Map<String, PackPoiEntry>?, String>((ref, islandId) async {
  if (ref.watch(activePackLocaleProvider) == null) return null;
  final manifest = await ref.watch(activePackProvider.future);
  if (manifest == null) return null;
  final loc = manifest.locations[islandId];
  if (loc == null) return null;
  final bytes = await ref
      .watch(langPackServiceProvider)
      .readCachedFile(manifest.locale, loc.file);
  if (bytes == null) return null;
  final decoded = jsonDecode(utf8.decode(bytes));
  if (decoded is! List) return null;
  // Битая запись не роняет весь пак: пропускаем её, остальные точки живут.
  final out = <String, PackPoiEntry>{};
  for (final raw in decoded) {
    if (raw is! Map) continue;
    final id = raw['id'];
    if (id is! String || id.isEmpty) continue;
    try {
      out[id] = PackPoiEntry.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      // Пропускаем битую запись точки.
    }
  }
  return out;
});


/// Точки пакета для ВСЕХ локаций манифеста: islandId → (poiId → запись).
/// Для поверхностей, читающих весь каталог сразу (поиск по индексу),
/// без подписки на poisFamily каждой локации.
final packAllPoisProvider =
    FutureProvider<Map<String, Map<String, PackPoiEntry>?>>((ref) async {
  if (ref.watch(activePackLocaleProvider) == null) return const {};
  final manifest = await ref.watch(activePackProvider.future);
  if (manifest == null) return const {};
  final out = <String, Map<String, PackPoiEntry>?>{};
  for (final islandId in manifest.locations.keys) {
    out[islandId] = await ref.watch(packPoisProvider(islandId).future);
  }
  return out;
});
