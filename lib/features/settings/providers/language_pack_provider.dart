import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/logger.dart';
import '../../content/models/lang_pack.dart' show LangPackDigestException;
import '../../content/services/lang_pack_service.dart';
import '../../content/services/lang_pack_storage_base.dart';
import '../services/online_status.dart';
import 'locale_provider.dart';

/// Статус языкового pack'а контента для локали.
///
/// ru-RU — всегда [LanguagePackReady] (текст и аудио в бандле);
/// остальные локали — pack докачивается отдельно (content pack layer).
sealed class LanguagePackStatus {
  const LanguagePackStatus();
}

/// Pack есть локально — локаль применяется сразу.
class LanguagePackReady extends LanguagePackStatus {
  const LanguagePackReady();
}

/// Pack качается; [progress] — доля 0..1.
class LanguagePackDownloading extends LanguagePackStatus {
  const LanguagePackDownloading(this.progress);

  final double progress;
}

/// Pack'а нет локально — переключение на локаль отложено.
class LanguagePackMissing extends LanguagePackStatus {
  const LanguagePackMissing();
}

/// Скачка pack'а упала (N20): [offline] — причина в отсутствии сети,
/// [stale] — файлы пака не совпали с манифестом (пак обновлён на сервере),
/// поэтому повтор — это «обновление», а не слепая попытка.
/// Статус производный: in-flight всегда снимается в finally, свитчер
/// не «висит» в Downloading; retry — повторный запрос через
/// [requestAppLocaleProvider] (re-run [bootstrapContentPackProvider]).
class LanguagePackFailed extends LanguagePackStatus {
  const LanguagePackFailed({this.offline = false, this.stale = false, this.storage = false});

  final bool offline;

  /// sha256 файлов пака разошлись с манифестом даже после свежей скачки.
  final bool stale;

  /// Пак скачан, но сохранить его на устройстве не удалось
  /// (Cache API недоступен / квота) — не сетевая ошибка.
  final bool storage;
}

/// Хранилище языковых pack'ов.
///
/// Реализация — [LangPackServiceStore]: адаптер поверх
/// `lang_pack_service` (lib/features/content/services/lang_pack_service.dart,
/// pack'и с Caddy на Frankfurt) — статусы downloading/ready по сервису и
/// скачка pack'а по запросу.
abstract class LanguagePackStore {
  /// Текущий статус pack'а локали.
  LanguagePackStatus statusFor(Locale locale);

  /// Помечает pack языка закешированным (после загрузки сервисом).
  void markCached(String languageCode);
}

/// Активные скачки pack'ов: packLocale → прогресс 0..1.
///
/// Реактивный сигнал для [languagePackStatusProvider] (статус downloading
/// с прогрессом) — обновляется адаптером [LangPackServiceStore].
final packDownloadsInFlightProvider =
    StateProvider<Map<String, double>>((ref) => const {});

/// Причина неудачной скачки pack'а (N20 + LANG-LOAD): офлайн и/или
/// расхождение файлов с манифестом (stale — пак обновлён на сервере).
class PackDownloadFailure {
  const PackDownloadFailure({this.offline = false, this.stale = false, this.storage = false});

  final bool offline;

  final bool stale;

  /// Сбой локального хранилища (Cache API / диск), не сети.
  final bool storage;
}

/// Неудачные скачки pack'ов (N20): packLocale → причина.
/// Реактивный сигнал для [languagePackStatusProvider] (статус failed);
/// очищается при старте новой скачки и при успехе.
final packDownloadFailuresProvider =
    StateProvider<Map<String, PackDownloadFailure>>((ref) => const {});

/// Проверка сети перед скачкой pack'а: web — navigator.onLine,
/// native — всегда true (офлайн ловится по ошибке скачки,
/// см. [isOfflineError]). В тестах — оверрайд провайдера.
final onlineCheckerProvider = Provider<bool Function()>((ref) => isOnlineNow);

/// Регистрация слушателя «сеть вернулась» (N6-F2): web — браузерное
/// событие `online`, native — no-op. Вынесено в провайдер, чтобы в тестах
/// подменить фейком и дёрнуть колбэк вручную.
final onlineListenerRegistrarProvider = Provider<OnlineListenerRegistrar>(
  (ref) => addOnlineListener,
);

/// Адаптер [LanguagePackStore] поверх [LangPackService] — реальный
/// backing store: ready, когда пак в индексе сервиса; downloading(progress),
/// пока скачка в полёте; missing иначе. ru-RU всегда ready (бандл).
class LangPackServiceStore implements LanguagePackStore {
  LangPackServiceStore(this._ref, this._service);

  final Ref _ref;
  final LangPackService _service;

  @override
  LanguagePackStatus statusFor(Locale locale) {
    final packLocale = packLocaleForUiLocale(locale);
    if (packLocale == null || packLocale == 'ru-RU') {
      return const LanguagePackReady();
    }
    final progress = _ref.read(packDownloadsInFlightProvider)[packLocale];
    if (progress != null) {
      return LanguagePackDownloading(progress);
    }
    // Сервис — единственный источник правды (M1): сначала индекс сервиса,
    // затем in-memory зеркало (реактивный сигнал, производное того же индекса).
    if (_service.isDownloaded(packLocale)) {
      return const LanguagePackReady();
    }
    if (_ref.read(cachedLanguagePacksProvider).contains(locale.languageCode)) {
      return const LanguagePackReady();
    }
    // N20: последняя скачка упала — failed (а не вечный missing/downloading).
    final failed = _ref.read(packDownloadFailuresProvider)[packLocale];
    if (failed != null) {
      return LanguagePackFailed(
        offline: failed.offline,
        stale: failed.stale,
        storage: failed.storage,
      );
    }
    return const LanguagePackMissing();
  }

  @override
  void markCached(String languageCode) {
    // Делегируем сервису (его индекс — единственный персистнутый источник)...
    final packLocale = packLocaleForUiLocale(Locale(languageCode));
    if (packLocale != null && packLocale != 'ru-RU') {
      _service.markDownloaded(packLocale);
    }
    // ...и обновляем UI-зеркало ПРОИЗВОДНЫМ значением из индекса сервиса (M1),
    // а не дописываем код руками — иначе зеркало расходилось бы с индексом.
    final codes = _service
        .downloadedPacks()
        .keys
        .map((p) => p.split('-').first)
        .toSet();
    _ref.read(cachedLanguagePacksProvider.notifier).state = codes;
  }

  /// Скачивает pack локали, если его нет в кеше; прогресс уходит в
  /// [packDownloadsInFlightProvider]; по завершении — [markCached]
  /// (watcher применит ожидающую локаль).
  ///
  /// N20: ошибка/отмена/таймаут скачки (или офлайн-запрос) записываются в
  /// [packDownloadFailuresProvider] (статус failed, офлайн-флаг), а in-flight
  /// снимается в finally — свитчер не остаётся в Downloading. Pending
  /// сохраняется: повторный запрос (retry) снова зовёт эту же скачку.
  Future<void> downloadIfMissing(Locale locale) async {
    final packLocale = packLocaleForUiLocale(locale);
    if (packLocale == null || packLocale == 'ru-RU') return;
    if (_service.isDownloaded(packLocale)) {
      markCached(locale.languageCode);
      return;
    }
    if (_ref.read(packDownloadsInFlightProvider).containsKey(packLocale)) {
      return;
    }

    void setInFlight(double? progress) {
      final current = _ref.read(packDownloadsInFlightProvider);
      final next = {...current};
      if (progress == null) {
        next.remove(packLocale);
      } else {
        next[packLocale] = progress;
      }
      _ref.read(packDownloadsInFlightProvider.notifier).state = next;
    }

    void setFailure(bool offline, {bool stale = false, bool storage = false}) {
      final next = {..._ref.read(packDownloadFailuresProvider)};
      next[packLocale] = PackDownloadFailure(offline: offline, stale: stale, storage: storage);
      _ref.read(packDownloadFailuresProvider.notifier).state = next;
    }

    void clearFailure() {
      final current = _ref.read(packDownloadFailuresProvider);
      if (!current.containsKey(packLocale)) return;
      final next = {...current}..remove(packLocale);
      _ref.read(packDownloadFailuresProvider.notifier).state = next;
    }

    setInFlight(0);
    clearFailure();
    var ok = false;
    // LANG-LOAD: расхождение sha256 файла с манифестом — почти всегда
    // следствие свежего пака на сервере при старом кеше (или наоборот).
    // Это не «сеть отвалилась»: чистим устаревший пак и качаем заново,
    // чтобы пользователь получил обновление, а не мёртвую ошибку.
    var retriedAfterStale = false;
    try {
      // Офлайн-запрос: сеть не дёргаем, сразу офлайн-ошибка (N20).
      if (!_ref.read(onlineCheckerProvider)()) {
        throw const LangPackOfflineException();
      }
      while (true) {
        try {
          await _service.downloadPack(packLocale, onProgress: setInFlight);
          ok = true;
          break;
        } on LangPackDigestException catch (e) {
          if (retriedAfterStale) rethrow;
          retriedAfterStale = true;
          AppLogger.warning(
            '[LangPack] $packLocale: файл ${e.file} разошёлся с манифестом — '
            'кеш признан устаревшим, повторная скачка',
          );
          _service.invalidatePack(packLocale);
        }
      }
    } catch (e, st) {
      final storage = e is PackStorageException;
      final offline = !storage &&
          (isOfflineError(e) || !_ref.read(onlineCheckerProvider)());
      final stale = e is LangPackDigestException;
      AppLogger.error(
        '[LangPack] скачка $packLocale не удалась '
        '(offline=$offline, stale=$stale, storage=$storage)',
        error: e,
        stackTrace: st,
      );
      setFailure(offline, stale: stale, storage: storage);
    } finally {
      // Любой исход (ошибка/отмена/таймаут) снимает in-flight.
      setInFlight(null);
    }
    if (ok) {
      // Помечаем кеш — watcher увидит ready и применит ожидающую локаль.
      markCached(locale.languageCode);
    }
  }
}

/// Хранилище pack'ов: адаптер поверх [LangPackService].
final languagePackStoreProvider = Provider<LanguagePackStore>(
  (ref) => LangPackServiceStore(ref, ref.watch(langPackServiceProvider)),
);

/// Статус pack'а для локали: ru — всегда ready (в бандле), остальные —
/// по [LanguagePackStore].
final languagePackStatusProvider =
    Provider.family<LanguagePackStatus, Locale>((ref, locale) {
  if (locale.languageCode == kDefaultLocale.languageCode) {
    return const LanguagePackReady();
  }

  // Кеш, активные скачки и неудачные попытки — реактивные зависимости:
  // когда pack появляется локально, меняется прогресс или падает скачка,
  // статус пересчитывается и [languagePackWatcherProvider] применяет
  // ожидающую локаль.
  ref.watch(cachedLanguagePacksProvider);
  ref.watch(packDownloadsInFlightProvider);
  ref.watch(packDownloadFailuresProvider);

  return ref.watch(languagePackStoreProvider).statusFor(locale);
});

/// Локаль, которую пользователь выбрал, но pack которой ещё не готов.
/// null — отложенного переключения нет.
final pendingLocaleProvider = StateProvider<Locale?>((ref) => null);

/// ЕДИНЫЙ путь бутстрапа контент-пака для локали: ru-RU — ничего (бандл),
/// pack уже в кеше — помечаем UI-кеш, иначе — скачка через сервис.
///
/// Зовётся из всех путей, приводящих к locale != ru: тап свитчера
/// ([requestAppLocaleProvider]), deep link ?lang= и восстановление из
/// персиста (оба — через [languagePackWatcherProvider], слушающий
/// [localeProvider]). Без общего пути deep link/restore применяли язык
/// интерфейса, но pack не докачивали — контент оставался русским.
final bootstrapContentPackProvider = Provider<Future<void> Function(Locale)>((ref) {
  return (locale) async {
    final store = ref.read(languagePackStoreProvider);
    if (store is LangPackServiceStore) {
      await store.downloadIfMissing(locale);
    }
  };
});

/// Запрос смены языка интерфейса: pack готов — применяем сразу через
/// LocaleController; pack качается — запоминаем в [pendingLocaleProvider];
/// pack отсутствует — pending + скачка через общий бутстрап
/// ([bootstrapContentPackProvider], прогресс в статусе), по завершении
/// watcher применит локаль сам.
///
/// Возвращается замыканием из провайдера, чтобы вызывать и из виджетов
/// (`ref.read(requestAppLocaleProvider)(locale)`), и из тестов через
/// ProviderContainer (await — дождаться конца скачки).
final requestAppLocaleProvider = Provider<Future<void> Function(Locale)>((ref) {
  return (locale) async {
    // Статус читаем напрямую из store — family-провайдер может отдавать
    // stale-значение сразу после инвалидации пака.
    final status = ref.read(languagePackStoreProvider).statusFor(locale);

    if (status is LanguagePackReady) {
      ref.read(pendingLocaleProvider.notifier).state = null;
      ref.read(localeProvider.notifier).setLocale(locale);
      return;
    }

    ref.read(pendingLocaleProvider.notifier).state = locale;

    // Missing — первая попытка, Failed (N20) — retry: обе зовут общий
    // бутстрап, который перезапускает скачку pack'а.
    if (status is LanguagePackMissing || status is LanguagePackFailed) {
      await ref.read(bootstrapContentPackProvider)(locale);
    }
  };
});

/// Автоприменение: pack для ожидающей локали стал ready — переключаем
/// язык и сбрасываем pending. KeepAlive: читается один раз из
/// `_IslandGuideAppState.initState`; `ref.listen` внутри тела держит
/// провайдер реактивным (смена pending или кеша pack'ов будит его).
final languagePackWatcherProvider = Provider<void>((ref) {
  // Бутстрап пака на ЛЮБОМ пути смены локали: deep link ?lang=en и
  // восстановление из персиста меняют localeProvider напрямую (без
  // requestAppLocale) — pack обязан докачаться и на этих путях.
  void bootstrapPack(Locale locale) {
    final code = locale.languageCode;
    if (code == kDefaultLocale.languageCode) {
      return;
    }
    // Статус читаем напрямую из store, а не из languagePackStatusProvider:
    // внутри слушателя cachedLanguagePacksProvider family-провайдер ещё
    // отдаёт прежнее (stale) значение — пак после инвалидации не
    // перекачивался бы на http-origin (Cache API недоступен).
    final status = ref.read(languagePackStoreProvider).statusFor(locale);
    if (status is LanguagePackReady) {
      if (!ref.read(cachedLanguagePacksProvider).contains(code)) {
        // Пак скачан (индекс сервиса), но UI-кеш потерян — восстанавливаем,
        // он реактивный сигнал для activePackLocaleProvider и статуса.
        ref.read(languagePackStoreProvider).markCached(code);
      }
      // Пак готов — теперь выбор можно персистить (?lang= до готовности
      // пака намеренно не сохраняется, см. locale_provider).
      ref.read(localeProvider.notifier).setLocale(locale);
      return;
    }
    // P1 (аудит UI): на пути restore/deep-link pack тоже висит в pending —
    // иначе LanguagePackNotice не рендерится (он глядит только на pending),
    // и упавшая/идущая скачка на системной en-локали молчащая: весь хром
    // по-английски, контент по-русски, без единого сообщения.
    ref.read(pendingLocaleProvider.notifier).state = locale;
    if (status is LanguagePackMissing) {
      unawaited(ref.read(bootstrapContentPackProvider)(locale));
    }
  }

  // Стартовая локаль (восстановлена из персиста или системная).
  // Бутстрап откладываем на микротаск: прямой вызов во время инициализации
  // watcher'а модифицировал бы StateProvider'ы в момент build — Riverpod это
  // запрещает («not allowed to modify other providers during their
  // initialization»). Флаг disposed — чтобы отложенный вызов не трогал
  // контейнер после dispose (тесты).
  var disposed = false;
  ref.onDispose(() => disposed = true);
  // Guards the A8-2 hold: пока watcher сам удерживает локаль на bundled-языке,
  // слушатель localeProvider не должен принимать hold за явный выбор (A8-1).
  var holding = false;
  unawaited(Future<void>(() {
    if (disposed) {
      return;
    }
    // К моменту микротаска мог уже примениться deep link ?lang= — берём
    // ТЕКУЩУЮ локаль, а не зафиксированную при чтении провайдера (A8-1).
    final current = ref.read(localeProvider);
    // A8-2: стартовая локаль != ru без готового pack'а — держим UI на
    // bundled-языке (ru) до конца скачки, иначе окно смешанного языка
    // (en-хром + ru-контент). По готовности pack'а applyIfReady применит
    // локаль — UI и контент переключатся в одном кадре.
    final status = ref.read(languagePackStoreProvider).statusFor(current);
    if (current.languageCode != kDefaultLocale.languageCode &&
        status is! LanguagePackReady) {
      holding = true;
      ref.read(localeProvider.notifier).holdLocale(kDefaultLocale);
      holding = false;
    }
    bootstrapPack(current);
  }));

  ref.listen<Locale>(localeProvider, (_, next) {
    // A8-1: явная смена локали (deep link/свитчер) отменяет pending
    // автобутстрапа для ДРУГОЙ локали — автоскачка не должна перезаписать
    // явный выбор, когда её pack докачается. Автоприменение (applyIfReady)
    // всегда ставит locale == pending, а hold гасится флагом holding,
    // поэтому здесь срабатывает только явный выбор.
    final pending = ref.read(pendingLocaleProvider);
    if (!holding && pending != null && pending != next) {
      ref.read(pendingLocaleProvider.notifier).state = null;
    }
    bootstrapPack(next);
    // Повтор упавшей скачки при явной смене на локаль с Missing/Failed
    // (как по nonce ниже): deep link ?lang=en после hold — тот же retry.
    final status = ref.read(languagePackStoreProvider).statusFor(next);
    if (status is LanguagePackMissing || status is LanguagePackFailed) {
      unawaited(ref.read(bootstrapContentPackProvider)(next));
    }
  });

  // N17: повторный deep link ?lang= при уже активной локали — событие
  // localeProvider не даёт, но бутстрап пака обязан перезапуститься
  // (повтор упавшей скачки — статус Failed тоже уходит в скачку заново).
  ref.listen<int>(langParamNonceProvider, (_, _) {
    final locale = ref.read(localeProvider);
    // A8-1: повторный deep link с уже активной локалью — тоже явный выбор:
    // он отменяет pending автобутстрапа для другой локали (сценарий: старт
    // на en-устройстве, UI удержан на ru, пришёл ?lang=ru).
    final pending = ref.read(pendingLocaleProvider);
    if (pending != null && pending != locale) {
      ref.read(pendingLocaleProvider.notifier).state = null;
    }
    bootstrapPack(locale);
    final status = ref.read(languagePackStoreProvider).statusFor(locale);
    if (status is LanguagePackMissing || status is LanguagePackFailed) {
      unawaited(ref.read(bootstrapContentPackProvider)(locale));
    }
  });

  void applyIfReady(Locale? pending) {
    if (pending == null) {
      return;
    }

    // Внутри listen-колбэка family-провайдер может отдать закешированный
    // статус — читаем store напрямую, он видит свежий кеш pack'ов.
    final status = pending.languageCode == kDefaultLocale.languageCode
        ? const LanguagePackReady()
        : ref.read(languagePackStoreProvider).statusFor(pending);

    if (status is LanguagePackReady) {
      ref.read(localeProvider.notifier).setLocale(pending);
      ref.read(pendingLocaleProvider.notifier).state = null;
    }
  }

  ref.listen<Locale?>(pendingLocaleProvider, (_, next) => applyIfReady(next));

  ref.listen<Set<String>>(
    cachedLanguagePacksProvider,
    (prev, next) {
      applyIfReady(ref.read(pendingLocaleProvider));
      // N-F9: пак активной/ожидающей локали исчез из индекса (Cache API
      // evicted, digest-рассинхрон, ручная чистка) — статус стал Missing,
      // перезапускаем скачку сам, иначе «вечный» смешанный язык до ручного
      // re-toggle. bootstrapPack при Missing и выставляет pending (notice),
      // и зовёт скачку; при Downloading/Failed лишних запросов не делает.
      final Locale locale =
          ref.read(pendingLocaleProvider) ?? ref.read(localeProvider);
      final code = locale.languageCode;
      if (code == kDefaultLocale.languageCode) return;
      if (prev != null && prev.contains(code) && !next.contains(code)) {
        bootstrapPack(locale);
      }
    },
  );

  // N6-F2 (web): браузерное событие `online` — возврат сети после
  // прерванной/упавшей скачки пака повторяет её автоматически (как
  // AppLifecycleState.resumed на native, см. app.dart).
  final removeOnlineListener = ref.read(onlineListenerRegistrarProvider)(
    () => unawaited(retryFailedPackDownload(ref.read)),
  );
  ref.onDispose(removeOnlineListener);

  ref.listen<Map<String, double>>(
    packDownloadsInFlightProvider,
    (_, _) => applyIfReady(ref.read(pendingLocaleProvider)),
  );
});

/// N-F11/N6-F2: повтор упавшей/прерванной скачки языкового pack'а при
/// возврате сети. Зовётся из [_IslandGuideAppState.didChangeAppLifecycleState
/// (resumed)] (native) и из web-события `online` (languagePackWatcherProvider).
///
/// Повторяем, только если локаль всё ещё запрошена (активная или pending) и
/// pack для неё отсутствует/последняя скачка упала — иначе лишних запросов
/// по каждому событию нет. Принимает функцию чтения провайдеров, чтобы
/// работало и с WidgetRef, и с ProviderContainer в тестах.
Future<void> retryFailedPackDownload(
  T Function<T>(ProviderListenable<T> provider) read,
) async {
  final Locale locale = read(pendingLocaleProvider) ?? read(localeProvider);
  if (locale.languageCode == kDefaultLocale.languageCode) return;
  final status = read(languagePackStoreProvider).statusFor(locale);
  if (status is LanguagePackMissing || status is LanguagePackFailed) {
    await read(bootstrapContentPackProvider)(locale);
  }
}
