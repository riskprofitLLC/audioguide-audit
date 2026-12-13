import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
// A1: AnnotatedRegion<SystemUiOverlayStyle> системных панелей.
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router.dart';
import 'theme.dart';
import 'background_audio_title_watcher.dart';
import '../l10n/app_localizations.dart';
import '../features/settings/providers/language_pack_provider.dart';
import '../features/settings/providers/listened_providers.dart';
import '../features/audio/providers/audio_error_watcher.dart';
import '../features/audio/services/background_audio.dart';
import '../features/audio/services/pack_audio_cache.dart';
import '../features/settings/providers/locale_provider.dart';
import '../features/settings/providers/settings_providers.dart';
import '../features/audio/presentation/widgets/mini_player.dart';
import '../core/services/analytics.dart';

class IslandGuideApp extends ConsumerStatefulWidget {
  const IslandGuideApp({super.key});

  @override
  ConsumerState<IslandGuideApp> createState() => _IslandGuideAppState();
}

class _IslandGuideAppState extends ConsumerState<IslandGuideApp>
    with WidgetsBindingObserver {
  /// N-F11/N6-F2 (аудит #5/#6, native-часть): возврат приложения в
  /// foreground — возможный возврат сети; если pack для всё ещё запрошенной
  /// локали не скачан и последняя скачка упала, повторяем её автоматически
  /// (web-часть — браузерное событие `online`,
  /// см. languagePackWatcherProvider).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(retryFailedPackDownload(ref.read));
    }
    // O2 (аудит 7): пауза/suspend/закрытие приложения — сбрасываем все
    // отложенные записи LRU-индексов кеша аудио, иначе kill процесса
    // теряет все LRU-touch'и после последнего сохранения.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(flushAllPendingPackAudioIndexes());
    }
    // Аналитика: при закрытии приложения досылаем накопленные события
    // (no-op без ANALYTICS_URL).
    if (state == AppLifecycleState.detached) {
      unawaited(Analytics.flush());
    }
  }

  /// Отладочный флаг ночной темы (B5, 11-й проход):
  /// `flutter run --dart-define=APP_DARK=true` подставляет
  /// [AppTheme.dark] и [AppPalette.dark] — превью для поиска мест
  /// с хардкодом цвета. В release не действует: релиз всегда
  /// светлый.
  static const bool _appDarkFlag = bool.fromEnvironment('APP_DARK');
  @override
  void initState() {
    super.initState();

    // Аналитика (TASK E4): no-op без --dart-define=ANALYTICS_URL.
    Analytics.track('app_open');

    // Слежение за «прослушанностью» треков (B2.2, 8-й проход):
    // keepAlive-провайдер, один раз за сессию — события приходят
    // и от автогида, и от мини-плеера, и от карточки плеера.
    ref.read(listenedWatcherProvider);

    // Титул трека в медиа-уведомлении/lock screen (N5): локализованное
    // название точки вместо имени файла — keepAlive, один раз за сессию.
    ref.read(backgroundAudioTitleWatcherProvider);

    // Ошибки плеера в снекбар (H2 аудита audio-слоя): тихий отказ
    // загрузки следующего предложения трека — keepAlive, один раз за сессию.
    ref.read(audioErrorWatcherProvider);

    // Сохранённая скорость плеера — к глобальному плееру сразу
    // (Б4, замечание Sonnet): раньше провайдер читался только в
    // build AudioGuidePlayer — автогид и мини-плеер играли 1×,
    // пока пользователь не открывал страницу точки.
    ref.read(playbackSpeedProvider);

    // Deep link ?lang=ru|en: роутер дергает hook при разборе
    // любого адреса (старт и навигация) — применяем к языку.
    // На старте redirect роутера выполняется во время build: прямая
    // запись в Notifier.state из redirect роняет маршрут в
    // errorBuilder («Страница не найдена»), поэтому применение
    // откладываем до конца кадра.
    AppRouter.onLangParam = (lang) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(localeProvider.notifier).applyLangParam(lang);
      });
    };

    // Автоприменение языка: pack для pending-локали докачался —
    // язык переключается сам (keepAlive, один раз за сессию).
    ref.read(languagePackWatcherProvider);

    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppRouter.onLangParam = null;
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {

    // Автозапуск голосового гида при входе в радиус POI слушается
    // на экране карты (MapPage): GPS не запрашивается с самого
    // запуска приложения, а только после осознанного открытия карты.

    final themeMode = ref.watch(themeModeProvider);

    // Локаль интерфейса — из LocaleController (персист `app_locale`,
    // дефолт — системная, если поддержана, иначе ru).
    final locale = ref.watch(localeProvider);

    // Локаль фоновых медиа-уведомлений (lock screen) следует за языком.
    backgroundAudioLocale = locale;

    // Ночное превью отладочным флагом (B5) жёстко перекрывает
    // настройку; иначе — настройка из шторки (D3).
    final effectiveMode = _appDarkFlag && !kReleaseMode
        ? ThemeMode.dark
        : themeMode;

    return MaterialApp.router(
      title: 'Island Guide',

      debugShowCheckedModeBanner: false,

      theme: AppTheme.light,

      // Ночная тема — из настройки шторки (D3) или превью-флага.
      darkTheme: AppTheme.dark,
      themeMode: effectiveMode,

      // Системные строки Material (тултипы, контекстные меню,
      // a11y-объявления) следуют за выбранной локалью интерфейса.
      locale: locale,

      supportedLocales: kSupportedLocales,

      // Неподдержанная системная локаль откатывается на ru.
      localeResolutionCallback: (systemLocale, supported) =>
          resolveAppLocale(systemLocale: systemLocale),

      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],

      routerConfig: AppRouter.router,

      // A1: системные панели следуют ЭФФЕКТИВНОЙ яркости темы — раньше
      // main.dart один раз ставил светлый стиль с хардкодом бумажного
      // цвета, и в тёмной теме значки статус-бара тонули на тёмном фоне.
      // AnnotatedRegion здесь перекрывает одноразовую установку из main
      // и пересчитывается при смене темы (в т.ч. ThemeMode.system).
      builder: (context, child) {
        final palette = AppPalette.of(context);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppColors.systemUiOverlayStyle(
            Theme.of(context).brightness,
            palette.surface,
          ),
          child: MediaQuery.withClampedTextScaling(
        // Крупные системные шрифты ломали фиксированные высоты —
        // но обрезка на 1.3 резала настройки доступности
        // (пользователи ставят 1.5–2.0). Поднято до 1.6 (P1-5,
        // 6-й проход): переполнения чипов/капсулы/строк дерева
        // закрыты, layout-тесты гоняются на textScale 1.6.
        minScaleFactor: 1.0,
        maxScaleFactor: 1.6,
        child: Stack(
          children: [
            // Глобальный SafeArea не ставим: hero-галереи деталей
            // уходят под статус-бар, страницы сами уважают отступы
            // (home — MediaQuery, карта — свой SafeArea, AppBar — M3).
            // Фон — из ТЕМЫ (B5): ночное превью не рвётся белой
            // подложкой, светлая тема получает ту же бумагу.
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: child!,
              ),
            ),

            // Мини-плеер играет поверх всех маршрутов, пока трек
            // звучит вне страницы своего POI.
            const MiniPlayerOverlay(),
          ],
        ),
        ),
      );
      },
    );
  }
}
