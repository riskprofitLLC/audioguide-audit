/// Контент из БД Frankfurt — единственный источник текстов (решение
/// владельца 30.11.2026: «БД — источник, устройство — кеш»).
///
/// Публичный read-only эндпоинт прокси (без пароля админки):
/// `GET <base>/location/<island>?lang=ru-RU|en-US` отдаёт предложения
/// точки (`sentence_content`) и метаданные (`content_meta`: названия и
/// полные статьи) одной локации.
///
/// Offline-first: ответ кешируется в Cache API (`db-content-<lang>`,
/// через общую абстракцию [LangPackStorage]) и используется без сети;
/// при наличии сети ответ СВЕРЯЕТСЯ ПО СОДЕРЖИМОМУ в фоне, и при
/// расхождении кеш перезаписывается, а ревизия локации растёт —
/// провайдеры читателя перечитывают её без перезагрузки страницы
/// (TASK CACHE-INVALIDATION: прежняя сверка сравнивала toString()
/// моделей, которых нет, поэтому кеш был заморожен навсегда).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/app_constants.dart';
import '../../../core/services/test_run_env.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/stress_markup.dart';
import '../../poi/models/poi.dart';
import '../../settings/providers/locale_provider.dart';
import 'lang_pack_service.dart' show packLocaleForUiLocale;
import 'markdown_blocks.dart';
import 'lang_pack_storage.dart';
import '../../audio/services/audio_url.dart';
import 'stress_marks.dart';
import '../../../core/utils/sentence_splitter.dart';

/// Одно предложение точки из `sentence_content`.
class DbSentence {
  const DbSentence({
    required this.poi,
    required this.sentence,
    required this.text,
    this.audioPath,
    this.durationMs,
  });

  final String poi;
  final int sentence;

  /// Чистый текст предложения: метки ударений (U+0301) в тексте НЕ
  /// хранятся — они генерируются из `stress_places` (см. [applyStress]).
  final String text;

  /// Путь файла в audio-store:
  /// `<locale>/<регион>/<локация>/<way|no-way>/<poi>/NNN.mp3`.
  final String? audioPath;

  final int? durationMs;
}

/// Метаданные точки из `content_meta` (название, статья и короткое
/// описание).
class DbPoiText {
  const DbPoiText({this.title, this.article, this.short});

  final String? title;

  /// Полный markdown статьи (с H1 и блоком квиза).
  final String? article;

  /// Короткое описание из `content_meta.short` — authoritative-версия:
  /// читатель показывает её как есть, а не пересчитывает из статьи
  /// (находка audit3-ui V4: два независимых представления одного
  /// описания расходились молча).
  final String? short;
}

/// Контент одной локации одного языка.
class DbLocationContent {
  const DbLocationContent({
    required this.island,
    required this.lang,
    required this.sentences,
    required this.texts,
    this.stress = const [],
    this.images = const {},
    this.locationName,
    this.exclusions = const {},
  });

  final String island;
  final String lang;
  final List<DbSentence> sentences;

  /// poiId → название/статья.
  final Map<String, DbPoiText> texts;

  /// Места ударений точки (`stress_places`) выбранного языка. Читатель их
  /// не использует (окраску видит только админка) и в кеш не пишет —
  /// поле осталось для админки и сверок.
  final List<StressMark> stress;

  /// Ссылки на фото точки из таблицы `poi_images`: poiId -> пути кадров
  /// в порядке съёмки. Язык для фото не нужен — одна таблица на все locales.
  final Map<String, List<String>> images;

  final String? locationName;

  /// Исключённые из этого языка предложения: poiId → номера (1-based).
  /// Задаются владельцем в админке («Исключить из TR»); сервер уже
  /// вырезает их из `sentences`, карта нужна для статьи (content_meta.text),
  /// которую сервер не трогает.
  final Map<String, List<int>> exclusions;

  /// Номера исключённых предложений точки (пусто — ничего не исключено).
  List<int> exclusionsOf(String poiId) =>
      exclusions[poiId] ?? const [];

  bool get isEmpty =>
      sentences.isEmpty && texts.isEmpty && images.isEmpty;

  List<DbSentence> sentencesOf(String poiId) {
    final excluded = exclusions[poiId];
    if (excluded == null || excluded.isEmpty) {
      return sentences.where((s) => s.poi == poiId).toList(growable: false);
    }
    final skip = excluded.toSet();
    return sentences
        .where((s) => s.poi == poiId && !skip.contains(s.sentence))
        .toList(growable: false);
  }

  /// Места ударений точки (оба цвета) из ответа API. Читатель ими не
  /// красит статью (окраску видит только админка) и в кеш их не пишет —
  /// accessor оставлен для сверок и тестов разбора ответа.
  List<StressMark> stressOf(String poiId) =>
      stress.where((m) => m.poi == poiId).toList(growable: false);

  /// Пути фото точки в порядке кадров (пусто — в БД ссылок нет).
  List<String> imagesOf(String poiId) {
    final list = images[poiId];
    return list == null ? const [] : List.unmodifiable(list);
  }

  String? articleOf(String poiId) => texts[poiId]?.article;

  String? titleOf(String poiId) => texts[poiId]?.title;
}

/// Абстракция HTTP-клиента (в тестах — фейк).
abstract class DbContentHttpClient {
  Future<String> get(Uri url);
}

final class HttpDbContentClient implements DbContentHttpClient {
  HttpDbContentClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  void close() => _client.close();

  @override
  Future<String> get(Uri url) async {
    final res = await _client.get(url).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode} для $url');
    }
    return res.body;
  }
}
/// Разбор ответа `/content/location/<island>?lang=` в модель.
///
/// Чистая функция — тестируется без сети. Терпима к отсутствующим
/// полям: битая строка не должна ронять всю локацию.
DbLocationContent? parseDbLocationJson(
  String body, {
  required String fallbackLang,
}) {
  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    // Не-JSON ответ (прокси/сеть) — считаем контента нет.
    return null;
  }
  if (decoded is! Map<String, Object?>) return null;

  final island = decoded['island'] as String? ?? '';
  if (island.isEmpty) return null;
  final lang = decoded['lang'] as String? ?? fallbackLang;

  final sentences = <DbSentence>[];
  final rawSentences = decoded['sentences'];
  if (rawSentences is List) {
    for (final raw in rawSentences) {
      if (raw is! Map<String, Object?>) continue;
      final poi = raw['poi'] as String?;
      final number = raw['sentence'];
      if (poi == null || poi.isEmpty || number is! int) continue;
      sentences.add(DbSentence(
        poi: poi,
        sentence: number,
        text: (raw['text'] as String?) ?? '',
        audioPath: raw['audio_path'] as String?,
        durationMs: (raw['duration_ms'] as num?)?.toInt(),
      ));
    }
  }

  final texts = <String, DbPoiText>{};
  final stress = <StressMark>[];
  // Ссылки на фото точки (poi_images): язык не нужен, порядок — по n.
  final images = <String, List<String>>{};
  String? locationName;

  // Места ударений точки (`stress_places`) — читательский источник
  // выделений: слово + предложение + цвет + буква.
  final rawStress = decoded['stress'];
  if (rawStress is List) {
    for (final raw in rawStress) {
      final mark = StressMark.fromJson(raw);
      if (mark != null) stress.add(mark);
    }
  }

  final rawImages = decoded['images'];
  if (rawImages is List) {
    // Порядок кадров задаёт номер n, а не имя файла: «…-10.jpg» алфавитом
    // встало бы перед «…-2.jpg» и галерея поехала бы не по порядку.
    final frames = <String, List<({int n, String path})>>{};
    for (final raw in rawImages) {
      if (raw is! Map<String, Object?>) continue;
      final poi = raw['poi'] as String?;
      final path = raw['path'] as String?;
      final n = raw['n'];
      if (poi == null || poi.isEmpty || path == null || path.isEmpty) continue;
      if (n is! int || n < 1) continue;
      (frames[poi] ??= <({int n, String path})>[]).add((n: n, path: path));
    }
    for (final entry in frames.entries) {
      entry.value.sort((a, b) => a.n.compareTo(b.n));
      images[entry.key] = [for (final f in entry.value) f.path];
    }
  }

  // Исключённые из языка предложения: {poi: [номера]}. Сервер уже
  // вырезал их из sentences; карта нужна для статьи (content_meta.text).
  final exclusions = <String, List<int>>{};
  final rawExclusions = decoded['exclusions'];
  if (rawExclusions is Map) {
    for (final entry in rawExclusions.entries) {
      final poi = entry.key?.toString() ?? '';
      final value = entry.value;
      if (poi.isEmpty || value is! List) continue;
      final nums = <int>[
        for (final v in value)
          if (v is num && v >= 1 && v == v.truncateToDouble()) v.toInt(),
      ];
      if (nums.isNotEmpty) exclusions[poi] = nums;
    }
  }

  final rawMeta = decoded['meta'];
  if (rawMeta is List) {
    for (final raw in rawMeta) {
      if (raw is! Map<String, Object?>) continue;
      final entity = raw['entity'] as String?;
      final id = raw['id'] as String?;
      final field = raw['field'] as String?;
      final value = raw['value'] as String?;
      if (entity == null || id == null || field == null) continue;
      if (entity == 'location') {
        if (field == 'name' && value != null && value.isNotEmpty) {
          locationName = value;
        }
        continue;
      }
      if (entity != 'poi') continue;
      // id вида `<island>/<poi-NN>`.
      final slash = id.indexOf('/');
      if (slash < 0) continue;
      final poiId = id.substring(slash + 1);
      if (poiId.isEmpty) continue;
      final current = texts[poiId] ?? const DbPoiText();
      texts[poiId] = DbPoiText(
        title: field == 'title' && value != null && value.isNotEmpty
            ? value
            : current.title,
        article: field == 'text' && value != null && value.isNotEmpty
            ? value
            : current.article,
        short: field == 'short' && value != null && value.isNotEmpty
            ? value
            : current.short,
      );
    }
  }

  return DbLocationContent(
    island: island,
    lang: lang,
    sentences: sentences,
    texts: texts,
    stress: stress,
    images: images,
    locationName: locationName,
    exclusions: exclusions,
  );
}

/// Базовый URL публичного контента по умолчанию.
///
/// На web — same-origin (как у языковых паков): origin страницы +
/// `/audioguide/admin/api/content`. Переопределяется сборкой:
/// `--dart-define=DB_CONTENT_URL=https://host/audioguide/admin/api/content`.
String defaultDbContentBaseUrl() {
  const configured = String.fromEnvironment('DB_CONTENT_URL');
  if (configured.isNotEmpty) return configured;
  if (kIsWeb) {
    return Uri.base
        .resolve('${AppConstants.audioBasePath}admin/api/content')
        .toString();
  }
  // V1 audit-code2: под flutter test боевые адреса недопустимы — прогон
  // ходил на прод (161 запрос из 47 файлов) и зависел от его ответа.
  // Пустая база даёт честный отказ без сети, тесты падают в бандл.
  if (runningUnderFlutterTest) return '';
  return '${AppConstants.webAppUrl}/admin/api/content';
}

/// Базовый URL audio-store для файлов предложений из БД.
/// Делегирует общему хелперу (audio_url.dart) — одна реализация на всех.
String dbAudioStoreBaseUrl() => audioStoreBaseUrl();

/// Сервис контента из БД с кешем устройства.
class DbContentService {
  DbContentService({
    DbContentHttpClient? httpClient,
    LangPackStorage? storage,
    String? baseUrl,
    void Function(String island)? onLocationUpdated,
    Duration? refreshCooldown,
  })  : _http = httpClient ?? HttpDbContentClient(),
        _storage = storage ?? createLangPackStorage(),
        _baseUrl = baseUrl ?? defaultDbContentBaseUrl(),
        _onLocationUpdated = onLocationUpdated,
        _refreshCooldown = refreshCooldown ?? DbContentService.refreshCooldown;

  final DbContentHttpClient _http;
  final LangPackStorage _storage;
  final String _baseUrl;

  /// Вызывается после перезаписи кеша локации: аргумент — id локации.
  /// Провайдер читателя растит по нему ревизию ([dbContentRevisionProvider]).
  final void Function(String island)? _onLocationUpdated;

  /// Кулдаун этого экземпляра (дефолт — [DbContentService.refreshCooldown]).
  final Duration _refreshCooldown;

  /// Кулдаун повторной фоновой сверки одной локации.
  ///
  /// Поиск и «Недавние» дёргают контент всех локаций каталога разом, а
  /// ревизия после правки перечитывает их ещё раз — без паузы один сеанс
  /// давал бы десятки запросов к БД на каждое изменение.
  static const Duration refreshCooldown = Duration(seconds: 30);

  /// Периодическая сверка уже загруженных локаций с сетью.
  ///
  /// Правка в админке доезжает до УЖЕ ОТКРЫТОГО читателя, а не только до
  /// следующей перезагрузки страницы. Каталог конечен (12 локаций), поэтому
  /// тик ограничен числом реально загруженных за сессию локаций.
  static const Duration revalidateInterval = Duration(seconds: 90);

  /// Незавершённые фоновые сверки по ключу «локация|язык» — параллельные
  /// вызовы не удваивают запросы к БД.
  final Map<(String, String), Future<void>> _refreshInFlight = {};

  /// Незавершённые загрузки при промахе кеша — параллельные load()
  /// одной локации/языка делят один сетевой запрос.
  final Map<(String, String), Future<DbLocationContent?>> _loadInFlight = {};

  /// Время последней сверки по ключу «локация|язык».
  ///
  /// Порядок ключей — порядок последней сверки (повторная запись ключа
  /// переставляет его в конец), он же список загруженных локаций для
  /// периодической сверки.
  final Map<(String, String), DateTime> _lastRefreshAt = {};

  Timer? _revalidateTimer;

  /// Пространство имён кеша: локаль хранилища — `db-<lang>`, файл —
  /// `<island>.json`. Индекс скачанных паков ([LangPackService]) этот
  /// префикс не трогает — паки и контент БД живут раздельно.
  static String cacheLocale(String lang) => 'db-$lang';

  Uri locationUri(String island, String lang) => Uri.parse(
        '$_baseUrl/location/$island',
      ).replace(queryParameters: {'lang': lang});

  /// Контент локации: кеш primero, сеть — только если кеша нет.
  ///
  /// Offline-first: без сети отдаётся ранее скачанное — последний удачный
  /// ответ, а не ошибка. При сети ответ сверяется в фоне по СОДЕРЖИМОМУ
  /// ([_refresh]): расхождение перезаписывает кеш и зовёт
  /// [_onLocationUpdated], провайдеры читателя перечитывают локацию.
  Future<DbLocationContent?> load(String island, String lang) async {
    final cached = await _readCache(island, lang);
    if (cached != null) {
      unawaited(_refresh(island, lang));
      return cached;
    }
    final key = (island, lang);
    final pending = _loadInFlight[key];
    if (pending != null) return pending;
    final task = _loadFromNetwork(island, lang).whenComplete(() {
      _loadInFlight.remove(key);
    });
    _loadInFlight[key] = task;
    return task;
  }

  Future<DbLocationContent?> _loadFromNetwork(String island, String lang) async {
    try {
      final fresh = await _fetch(island, lang);
      if (fresh != null && !fresh.isEmpty) {
        await _writeCache(island, lang, fresh);
        // Содержимое только что пришло из сети — это тоже сверка:
        // без отметки следующая же загрузка из кеша ушла бы в БД снова,
        // а периодический съезд не увидел бы эту локацию вовсе.
        _touchRefresh((island, lang));
      }
      return fresh;
    } catch (error) {
      AppLogger.warning('[DbContent] $island/$lang не загружен: $error');
      return null;
    }
  }

  Future<DbLocationContent?> _fetch(String island, String lang) async {
    final body = await _http.get(locationUri(island, lang));
    return parseDbLocationJson(body, fallbackLang: lang);
  }

  /// Отметка времени последней сверки; повторная запись ключа переставляет
  /// его в конец карты — порядок карты есть порядок последней сверки.
  void _touchRefresh((String, String) key) {
    _lastRefreshAt.remove(key);
    _lastRefreshAt[key] = DateTime.now();
  }

  /// Фоновая сверка кеша локации с сетью.
  ///
  /// Параллельные вызовы одной локации не удваивают запрос
  /// ([_refreshInFlight]), повторная сверка чаще [refreshCooldown]
  /// пропускается. Сравнение идёт по каноническому виду содержимого:
  /// прежняя сверка `old.toString() == fresh.toString()` всегда давала
  /// равенство (у модели нет toString), поэтому правка в БД не доезжала
  /// до читателя никогда — кеш был заморожен навсегда.
  Future<void> _refresh(String island, String lang) async {
    final key = (island, lang);
    final last = _lastRefreshAt[key];
    if (last != null && DateTime.now().difference(last) < _refreshCooldown) {
      return;
    }
    final pending = _refreshInFlight[key];
    if (pending != null) return pending;

    final task = _refreshUnlocked(island, lang).then((ok) {
      // Отметку ставим только при успехе: иначе сетевой сбой
      // замораживал бы сверку на весь кулдаун.
      if (ok) {
        // Повторная запись переставляет ключ в конец: порядок карты —
        // порядок последней сверки (для периодической сверки).
        _touchRefresh(key);
      }
    }).whenComplete(() {
      _refreshInFlight.remove(key);
    });
    _refreshInFlight[key] = task;
    return task;
  }

  Future<bool> _refreshUnlocked(String island, String lang) async {
    try {
      final fresh = await _fetch(island, lang);
      if (fresh == null || fresh.isEmpty) return false;
      final oldRaw = await _readCacheRaw(island, lang);
      final freshRaw = _encode(fresh);
      if (oldRaw == freshRaw) return true;
      await _writeCacheRaw(island, lang, freshRaw);
      _onLocationUpdated?.call(island);
      return true;
    } catch (e) {
      // Сеть недоступна — остаёмся на кеше.
      AppLogger.warning('[DbContent] сверка $island/$lang не удалась: $e');
      return false;
    }
  }

  Future<DbLocationContent?> _readCache(String island, String lang) async {
    try {
      final bytes = await _storage.read(cacheLocale(lang), '$island.json');
      if (bytes == null) return null;
      return _decode(bytes);
    } catch (e) {
      AppLogger.warning('[DbContent] кеш $island/$lang не прочитан: $e');
      return null;
    }
  }

  /// Сырой канонический вид кеша локации или null (нет кеша / он битый).
  Future<String?> _readCacheRaw(String island, String lang) async {
    try {
      final bytes = await _storage.read(cacheLocale(lang), '$island.json');
      if (bytes == null) return null;
      return utf8.decode(bytes);
    } catch (e) {
      AppLogger.warning('[DbContent] сырой кеш $island/$lang не прочитан: $e');
      return null;
    }
  }

  Future<void> _writeCache(
    String island,
    String lang,
    DbLocationContent content,
  ) =>
      _writeCacheRaw(island, lang, _encode(content));

  Future<void> _writeCacheRaw(
    String island,
    String lang,
    String raw,
  ) async {
    try {
      await _storage.write(
        cacheLocale(lang),
        '$island.json',
        Uint8List.fromList(utf8.encode(raw)),
      );
    } catch (error) {
      AppLogger.warning('[DbContent] кеш $island/$lang не записан: $error');
    }
  }

  /// Периодическая сверка уже загруженных локаций с сетью.
  ///
  /// Правка в админке доезжает до УЖЕ ОТКРЫТОГО читателя, а не только до
  /// следующей перезагрузки страницы. Каталог конечен (12 локаций), поэтому
  /// тик ограничен числом реально загруженных за сессию локаций; кулдаун и
  /// дедуп [_refresh] не дают лишних запросов к БД.
  void startPeriodicRevalidation({Duration? interval}) {
    stopPeriodicRevalidation();
    _revalidateTimer = Timer.periodic(
      interval ?? revalidateInterval,
      (_) => unawaited(revalidateLoaded()),
    );
  }

  void stopPeriodicRevalidation() {
    _revalidateTimer?.cancel();
    _revalidateTimer = null;
  }

  /// Сверка всех загруженных за сессию локаций (для периодического тика).
  Future<void> revalidateLoaded() => Future.wait([
        for (final key in List.of(_lastRefreshAt.keys))
          _refresh(key.$1, key.$2),
      ]);

  /// Завершение незавершённых фоновых сверок.
  ///
  /// Нужно тестам страж-инварианта «устаревший кеш обновляется» и перед
  /// закрытием приложения.
  Future<void> get backgroundSettled async {
    while (_refreshInFlight.isNotEmpty) {
      await Future.wait(List.of(_refreshInFlight.values));
    }
  }

  void dispose() {
    stopPeriodicRevalidation();
    _refreshInFlight.clear();
    _loadInFlight.clear();
    _lastRefreshAt.clear();
    final httpClient = _http;
    if (httpClient is HttpDbContentClient) httpClient.close();
  }
}

/// JSON-представление контента локации для кеша устройства.
Map<String, Object?> dbLocationContentToJson(DbLocationContent c) => {
      'island': c.island,
      'lang': c.lang,
      'locationName': c.locationName,
      // Исключённые из языка предложения — нужны офлайн для вырезания
      // из статьи (content_meta.text сервер не фильтрует).
      'exclusions': {
        for (final e in c.exclusions.entries) e.key: e.value,
      },
      'sentences': [
        for (final s in c.sentences)
          {
            'poi': s.poi,
            'sentence': s.sentence,
            'text': s.text,
            'audio_path': s.audioPath,
            'duration_ms': s.durationMs,
          }
      ],
      'meta': [
        for (final e in c.texts.entries) ...[
          if (e.value.title != null)
            {
              'entity': 'poi',
              'id': '${c.island}/${e.key}',
              'field': 'title',
              'value': e.value.title,
            },
          if (e.value.article != null)
            {
              'entity': 'poi',
              'id': '${c.island}/${e.key}',
              'field': 'text',
              'value': e.value.article,
            },
          if (e.value.short != null)
            {
              'entity': 'poi',
              'id': '${c.island}/${e.key}',
              'field': 'short',
              'value': e.value.short,
            },
        ],
      ],
      // Выделения в кеш читателя НЕ пишутся (находка audit3-ui V5):
      // окраску ударений видит только администратор в админке, читателю
      // статья отдаётся обычным текстом — места ехали в кеш каждого
      // устройства бесполезно. Ответ API их по-прежнему несёт.
      // Ссылки на фото — тоже в кеше: офлайн галереи строятся по ним.
      'images': [
        for (final entry in c.images.entries)
          for (var n = 0; n < entry.value.length; n++)
            {
              'poi': entry.key,
              'n': n + 1,
              'path': entry.value[n],
            }
      ],
    };

String _encode(DbLocationContent c) => jsonEncode(dbLocationContentToJson(c));

DbLocationContent? _decode(List<int> bytes) {
  try {
    return parseDbLocationJson(
      utf8.decode(bytes),
      fallbackLang: '',
    );
  } catch (_) {
    // Битый кеш — считаем, что его нет (перечитаем с сети).
    return null;
  }
}

/// Сервис контента БД (в тестах — оверрайд с фейковым http/storage).
///
/// Перезапись кеша локации растит её ревизию ([dbContentRevisionProvider]) —
/// читатель перечитывает контент без перезагрузки страницы. Периодическая
/// сверка довозит правку до уже открытой страницы; под flutter test таймер
/// не поднимается (pending timers роняют прогон).
final dbContentServiceProvider = Provider<DbContentService>((ref) {
  final service = DbContentService(
    onLocationUpdated: (island) {
      try {
        ref.read(dbContentRevisionProvider(island).notifier).state++;
      } catch (_) {
        // Контейнер уже уничтожен — инвалидировать некого.
      }
    },
  );
  if (!runningUnderFlutterTest) service.startPeriodicRevalidation();
  ref.onDispose(service.dispose);
  return service;
});

/// Ревизия кеша контента локации: рост заставляет провайдеры этой локации
/// перечитать БД. Правка одной точки не пересеёт все локации каталога —
/// поиск и «Недавние» перечитывают только затронутые.
final dbContentRevisionProvider =
    StateProvider.family<int, String>((ref, islandId) => 0);

/// Контент локации из БД для текущего языка интерфейса (или null —
/// сети нет и кеша нет: читатель работает по бандлу/паку как раньше).
final dbLocationContentProvider =
    FutureProvider.family<DbLocationContent?, String>((ref, islandId) async {
  ref.watch(dbContentRevisionProvider(islandId));
  final uiLocale = ref.watch(localeProvider);
  final lang = packLocaleForUiLocale(uiLocale) ?? 'ru-RU';
  return ref.watch(dbContentServiceProvider).load(islandId, lang);
});

/// Короткое описание точки из полной статьи БД.
///
/// Те же правила, что у `shortDescriptionFromMarkdown` в админке
/// (3 абзаца + 4-й, если сумма меньше 1500 символов), но на контентном
/// парсере блоков: квиз и заголовки в описание не попадают.
String dbShortDescription(String article) {
  final blocks = parseMarkdownBlocks(stripStressMarks(article));
  final paragraphs = <String>[];
  for (final block in blocks) {
    if (block is MdQuiz) continue;
    final text = blockPlainText(block).trim();
    if (text.isEmpty) continue;
    paragraphs.add(text);
  }
  if (paragraphs.isEmpty) return '';
  var picked = paragraphs.take(3).toList();
  if (paragraphs.length > 3 && picked.join().length < 1500) {
    picked = [...picked, paragraphs[3]];
  }
  return picked.join('\n\n');
}

/// URL файла предложения в audio-store (`audio_path` из БД).
///
/// [baseUrl] — явная база (прод-семантика проверяется тестом с этим
/// аргументом): дефолт под `flutter test` намеренно пустой.
String dbAudioUrl(String audioPath, {String? baseUrl, Object? version}) {
  final url = '${baseUrl ?? dbAudioStoreBaseUrl()}/$audioPath';
  // Версия в query — ключ кеша аудио: после переозвучки файл по тому же
  // пути меняется, и без версии плеер играет старые байты из кеша.
  return version == null ? url : '$url?v=$version';
}

/// Применяет контент БД к списку точек локации.
///
/// Из БД берутся название, описание и аудио ВЫБРАННОГО языка;
/// структура (координаты, категория, фото, маршруты) остаётся из
/// бандла/пака — в БД её нет. Точки без записи в БД не меняются.
List<Poi> applyDbContentToPois(List<Poi> pois, DbLocationContent? db) {
  if (db == null || db.isEmpty) return pois;
  return [
    for (final poi in pois)
      if (db.texts.containsKey(poi.id) ||
          db.sentencesOf(poi.id).isNotEmpty ||
          db.images[poi.id] != null)
        _withDbContent(poi, db)
      else
        poi,
  ];
}

/// Короткое описание точки с учётом исключённых из языка предложений.
/// `short` из БД — отдельный текст со своей нумерацией, поэтому по номерам
/// статьи его резать нельзя: при наличии исключений описание считается из
/// уже вырезанной статьи. Без исключений — прежнее поведение (short как есть).
String? _shortDescription(DbLocationContent db, String poiId, DbPoiText? meta) {
  final excluded = db.exclusionsOf(poiId).toSet();
  if (excluded.isEmpty) {
    final short = meta?.short;
    // Метки ударения в short не хранятся, но вырезаем на всякий случай:
    // текст уходит читателю как есть.
    if (short != null && short.trim().isNotEmpty) return stripStressMarks(short);
    final article = meta?.article;
    if (article != null && article.trim().isNotEmpty) {
      return dbShortDescription(article);
    }
    return null;
  }
  final article = meta?.article;
  if (article == null || article.trim().isEmpty) return null;
  final cut = removeExcludedSentences(article, excluded);
  if (cut.trim().isEmpty) return null;
  return dbShortDescription(cut);
}

Poi _withDbContent(Poi poi, DbLocationContent db) {
  final meta = db.texts[poi.id];
  final sentences = db.sentencesOf(poi.id)
    ..sort((a, b) => a.sentence.compareTo(b.sentence));
  final withAudio = sentences.where((s) => s.audioPath != null).toList();

  final images = db.images[poi.id];

  return poi.copyWith(
    title: meta?.title,
    // Фото точки — из таблицы poi_images; в БД ссылок нет (например у
    // точки без съёмки) — остаётся бундловый список.
    imagePaths: images,
    // Короткое описание — ИЗ БД (`content_meta.short`), а не пересчёт из
    // статьи: два представления одного описания расходились молча
    // (находка audit3-ui V4). Нет short — прежний пересчёт как фолбэк.
    description: _shortDescription(db, poi.id, meta) ?? poi.description,
    audioFileUrls: withAudio.isNotEmpty
        ? withAudio
            .map((s) => dbAudioUrl(s.audioPath!, version: s.durationMs ?? 0))
            .toList()
        : null,
    audioFileDurationsMs: withAudio.isNotEmpty
        ? withAudio.map((s) => s.durationMs ?? 0).toList()
        : null,
    audioSentences: withAudio.isNotEmpty ? withAudio.length : null,
  );
}
