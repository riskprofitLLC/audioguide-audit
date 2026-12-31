import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:island_guide/features/content/presentation/widgets/quiz_card.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../app/theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../l10n/l10n.dart';
import '../../../../core/utils/back_home.dart';
import '../../../../core/utils/format.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/widgets.dart';
import '../../../../core/widgets/detail_title.dart';
import '../../../../core/widgets/scroll_notification_filter.dart';
import '../../../../features/audio/presentation/widgets/audio_guide_player.dart';
import '../../../../features/content/presentation/widgets/image_gallery.dart';
import '../../../../features/content/providers/content_providers.dart';
import '../../../../features/content/services/db_content_service.dart';
import '../../../../features/favorites/providers/favorites_providers.dart';
import '../../../../features/map/presentation/widgets/map_controls_hover_lock.dart';
import '../../../../features/map/presentation/widgets/map_preview.dart';
import '../../../../features/navigation/presentation/tree_navigation_button.dart';
import '../../../../features/navigation/presentation/tree_navigation_sheet.dart';
import '../../../../features/poi/models/poi.dart';
import '../../../../features/poi/utils/poi_category.dart';
import '../../../../features/poi/utils/poi_title.dart';
import '../../../../features/poi/utils/poi_web_url.dart';
import '../../../../features/qr/qr_code_sheet.dart' show qrShareFileName, showPoiQrCodeSheet;
import '../../../../features/settings/providers/settings_providers.dart';
import '../../../../features/settings/presentation/widgets/language_pack_notice.dart';
import '../../../../core/services/analytics.dart';

export 'article_unavailable.dart' show ArticleUnavailable;
export 'parallax_hero.dart' show ParallaxHero, kHeroHeight, kHeroOverscroll;
export 'poi_meta_row.dart' show PoiMetaLine;
export 'poi_sticky_audio_bar.dart' show PoiStickyAudioBar;
export 'poi_weather_sheet.dart' show PoiWeatherSheetBody;

import 'article_unavailable.dart';
import 'parallax_hero.dart';
import 'poi_meta_row.dart';
import 'poi_sticky_audio_bar.dart';
import 'poi_weather_sheet.dart';

/// Страница точки интереса.
///
/// Открывается по `/poi/:id` (с опциональным параметром
/// `island`), загружает данные из офлайн-пакета острова.
/// Фото-галерея разворачивается во всю ширину экрана
/// (edge-to-edge, под статус-баром) и плавно «плывёт» при
/// прокрутке — параллакс.
///
/// Уход со страницы (назад, свайп, другой маршрут) НЕ
/// останавливает трек этой точки (A3, 9-й проход): мини-плеер
/// подхватывает его на любом экране. Остановка — только явная:
/// крестик/свайп мини-плеера, шторка «Сейчас играет» или
/// закрытие шторки POI на карте.
class PoiDetailPage extends ConsumerStatefulWidget {
  const PoiDetailPage({
    super.key,
    required this.poiId,
    this.islandId,
    this.heroFromFavorites = false,
  });

  final String poiId;
  final String? islandId;

  /// Открыта ли страница из списка ИЗБРАННОГО: hero-полёт кадра
  /// подхватывает тег ветки избранного 'fav-poi-image-…' — теги
  /// главной и избранного уникальны, обе страницы живут в
  /// стеке веток шелла (P1-4, 6-й проход).
  final bool heroFromFavorites;

  @override
  ConsumerState<PoiDetailPage> createState() => _PoiDetailPageState();
}

class _PoiDetailPageState extends ConsumerState<PoiDetailPage> {
  bool _showAppBarTitle = false;

  /// Позиция прокрутки для параллакса hero-галереи.
  final ValueNotifier<double> _scrollOffset = ValueNotifier(0);

  /// Прогресс чтения статьи (0..1) для полосы под статус-баром.
  final ValueNotifier<double> _readingProgress = ValueNotifier(0);

  /// Ключ плеера в статье (D5): по нему липкая панель узнаёт,
  /// что плеер уехал за верхний срез экрана.
  final GlobalKey _playerKey = GlobalKey();

  /// Плеер в статье не виден — внизу плавает панель
  /// play/pause + время.
  bool _playerOffscreen = false;

  /// Позиция плеера в статье: ушёл ли за верх экрана (D5).
  ///
  /// Вызывается и из скролл-нотификаций, и пост-фреймом после
  /// каждой перестройки: сдвиг раскладки без скролла (смена
  /// широкий/узкий, поворот, плашка языкового пака, догрузка
  /// статьи из БД) раньше оставлял флаг true — липкая панель и
  /// большой плеер оказывались на экране одновременно.
  void _evaluatePlayerOffscreen() {
    final ctx = _playerKey.currentContext;

    final box = ctx?.findRenderObject();

    if (ctx == null || box is! RenderBox || !box.attached) {
      if (_playerOffscreen) {
        _playerOffscreen = false;

        if (mounted) setState(() {});
      }

      return;
    }

    final dy = box.localToGlobal(Offset.zero).dy;

    final offscreen = dy + box.size.height < 0;

    if (offscreen != _playerOffscreen) {
      _playerOffscreen = offscreen;

      if (mounted) setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();

    // Аналитика (TASK E4): открытие точки.
    Analytics.track('poi_open', {
      'poi': widget.poiId,
      'island': widget.islandId ?? '',
    });

    // Недавние для поиска (P1-4): помним последние открытые.
    // Постфрейм: менять провайдер в build-фазе нельзя.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final island = widget.islandId ?? ref.read(currentIslandIdProvider);

      ref.read(recentItemsProvider.notifier).push(
        'poi:$island:${widget.poiId}',
      );
    });

    // Флаг липкой панели сверяется с геометрией КАЖДЫЙ кадр, а не
    // только по скролл-нотификациям: сдвиг раскладки без скролла
    // (смена широкий/узкий, поворот, плашка языкового пака,
    // догрузка статьи из БД) оставлял флаг true — панель висела
    // рядом с вернувшимся в кадр плеером статьи (жалоба владельца).
    _schedulePlayerOffscreenCheck();
  }

  /// Перерегистрирует себя на каждый кадр: чистый сдвиг раскладки
  /// виджет не перестраивает, поэтому проверка не может жить только
  /// в build. setState внутри — только при смене значения.
  void _schedulePlayerOffscreenCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _evaluatePlayerOffscreen();

      _schedulePlayerOffscreenCheck();
    });
  }

  @override
  void didUpdateWidget(covariant PoiDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.poiId != widget.poiId ||
        oldWidget.islandId != widget.islandId) {
      // Страница переиспользована для другой точки: сбрасываем
      // состояние прокрутки/шапки и заново пишем аналитику/недавние.
      _showAppBarTitle = false;
      _scrollOffset.value = 0;
      _playerOffscreen = false;

      Analytics.track('poi_open', {
        'poi': widget.poiId,
        'island': widget.islandId ?? '',
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        final island = widget.islandId ?? ref.read(currentIslandIdProvider);

        ref.read(recentItemsProvider.notifier).push(
          'poi:$island:${widget.poiId}',
        );
      });
    }
  }

  @override
  void dispose() {
    // Трек, запущенный на этой странице, НЕ останавливаем (A3,
    // 9-й проход): мини-плеер подхватывает его на любом экране,
    // остановка — только явная (крестик пилюли, шторка «Сейчас
    // играет», закрытие шторки POI на карте).
    _scrollOffset.dispose();
    _readingProgress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String effectiveIslandId = widget.islandId ?? ref.watch(currentIslandIdProvider);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    AppLogger.info(
      '[PoiDetailPage] build poiId=${widget.poiId} islandId=${widget.islandId} '
      'effective=$effectiveIslandId',
    );

    final poisAsync = ref.watch(poisFamily(effectiveIslandId));

    // Есть ли у точки фото/видео: «пустой» hero (светлый
    // плейсхолдер) требует ТЁМНЫХ значков статус-бара — светлые
    // на бежевой бумаге не читаются (A6).
    final poi = poisAsync.value
        ?.where((p) => p.id == widget.poiId)
        .firstOrNull;
    final hasHeroMedia =
        poi != null && (poi.imagePaths.isNotEmpty || poi.videoPath != null);

    // На широких экранах галерея стоит в колонке с отступом от
    // кромки — статус-бар всегда над БУМАГОЙ, значки только
    // тёмные (4-й проход). Порог синхронен порогу двух колонок
    // контента (P0-1, 5-й проход).
    final wideScreen = MediaQuery.sizeOf(context).width >= 900;

    // Поверх edge-to-edge hero-фото значки статус-бара светлые
    // (тёмный скрим), над развёрнутой шапкой — по яркости ТЕМЫ (A1):
    // раньше «не hero» состояние всегда жёстко ставило тёмные значки,
    // и в тёмной теме они тонули на тёмной поверхности.
    final onPaper = _showAppBarTitle || !hasHeroMedia || wideScreen;

    final paperDark =
        Theme.of(context).brightness == Brightness.dark;

    final overlayStyle = onPaper
        ? AppColors.systemUiOverlayStyle(
            paperDark ? Brightness.dark : Brightness.light,
            AppPalette.of(context).surface,
          )
        : const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  // Только вертикальный скролл самого списка:
                  // горизонтальный PageView галереи всплывает
                  // сюда же и своим pixels (~390) ломал параллакс
                  // и раскрывал шапку (A1).
                  if (!isVerticalRootScroll(notification)) {
                    return false;
                  }
                  _scrollOffset.value = notification.metrics.pixels;
                  final metrics = notification.metrics;
                  _readingProgress.value = metrics.maxScrollExtent > 0
                      ? (metrics.pixels / metrics.maxScrollExtent)
                          .clamp(0.0, 1.0)
                      : 0.0;
                  if (notification.metrics.pixels > 100 && !_showAppBarTitle) {
                    setState(() => _showAppBarTitle = true);
                  } else if (notification.metrics.pixels <= 100 && _showAppBarTitle) {
                    setState(() => _showAppBarTitle = false);
                  }

                  // Липкая панель аудио (D5): видимость — по
                  // фактической позиции плеера в статье.
                  _evaluatePlayerOffscreen();

                  return false;
                },
                child: poisAsync.when(
                  loading: () => const DetailSkeleton(),
                  error: (error, stack) => Center(
                    child: ErrorState(
                      onRetry: () =>
                          ref.invalidate(poisFamily(effectiveIslandId)),
                    ),
                  ),
                  data: (pois) {
                    final poi = pois.where((p) => p.id == widget.poiId).firstOrNull;
                    if (poi == null) {
                      return const Center(
                        child: NotFoundState(),
                      );
                    }
                    return _PoiDetailContent(
                      heroFromFavorites: widget.heroFromFavorites,
                      poi: poi,
                      islandId: effectiveIslandId,
                      theme: theme,
                      scrollOffset: _scrollOffset,
                      bottomInset: bottomInset,
                      playerKey: _playerKey,
                    );
                  },
                ),
              ),
            ),
            if (_showAppBarTitle)
              Positioned(
                key: const ValueKey('reading-progress'),
                top: MediaQuery.paddingOf(context).top,
                left: 0,
                right: 0,
                child: ReadingProgressBar(
                  progress: _readingProgress,
                  semanticLabel: appL10n(context).readingProgressSemantics,
                ),
              ),
            StickyAppBar(
              showTitle: _showAppBarTitle,
              title: poisAsync.maybeWhen(
                data: (pois) {
                  final found = pois
                      .where((p) => p.id == widget.poiId)
                      .firstOrNull;
                  return found == null ? '' : poiTitleForUi(context, found);
                },
                orElse: () => '',
              ),
              onBack: () => goBackOrHome(context),
              onFavorite: () => ref
                  .read(favoritesControllerProvider.notifier)
                  .toggle('$effectiveIslandId/${widget.poiId}'),
              onShare: () => _sharePoi(effectiveIslandId),
              onTree: () => showTreeNavigationSheet(context),
              // Погода и QR — единственные точки входа этих
              // действий: ряд над плеером удалён (решение
              // владельца), дублей в интерфейсе нет.
              onWeather: poi == null
                  ? null
                  : () => _showPoiWeather(poi.latitude, poi.longitude),
              onQr: poi == null
                  ? null
                  : () => showPoiQrCodeSheet(
                        context,
                        title: poiTitleForUi(context, poi),
                        url: poiWebUrl(poi.id, effectiveIslandId),
                        fileName: qrShareFileName(poi.id),
                      ),
              isFavorite: ref.watch(favoritesControllerProvider)
                  .contains('$effectiveIslandId/${widget.poiId}'),
            ),
            // Липкая панель аудио (D5): плеер статьи ушёл за
            // верх — управление остаётся под пальцем. Слева от
            // HomeButton (right:12): панель кончается на 76.
            if (_playerOffscreen &&
                poi != null &&
                poi.audioPath != null)
              Positioned(
                key: const ValueKey('poi-sticky-audio'),
                bottom: 12 + bottomInset,
                left: 16,
                right: 76,
                child: MapControlsHoverLock(
                  child: PoiStickyAudioBar(
                    assetPath: poi.audioAssetPath(effectiveIslandId),
                    sentencePaths: poi.sentenceAssetPaths(effectiveIslandId),
                    sentenceDurations: poi.sentenceDurations(effectiveIslandId),
                    totalDuration: poi.audioMs == null || poi.audioMs! <= 0
                        ? null
                        : Duration(milliseconds: poi.audioMs!),
                  ),
                ),
              ),
            Positioned(
              bottom: 12 + bottomInset,
              right: 12,
              child: const MapControlsHoverLock(
                child: HomeButton(),
              ),
            ),
            // Плавающие кнопки: только «дерево» (B3.3, 8-й проход) —
            // звезда переехала в ряд действий под заголовком.
            if (!_showAppBarTitle)
              Positioned(
                key: const ValueKey('detail-floating-actions'),
                // Вровень с пилюлей «назад» (topPadding + 8), а не
                // под статус-баром.
                top: MediaQuery.paddingOf(context).top + 8,
                right: 16,
                child: const TreeNavigationButton(),
              ),
          ],
        ),
      ),
    );
  }

  // Шторка погоды точки (единственный вход: кнопка верхней
  // строки) — прогноз по координатам самой достопримечательности.
  void _showPoiWeather(double latitude, double longitude) {
    showAppBottomSheet(
      context,
      title: appL10n(context).weatherAtPlace,
      maxHeightFactor: 0.8,
      builder: (sheetContext) => PoiWeatherSheetBody(
        latitude: latitude,
        longitude: longitude,
      ),
    );
  }

  // Название + ссылка: голый poi-XX получателю ничего не сообщает.
  void _sharePoi(String islandId) {
    final title = ref.read(poisFamily(islandId)).maybeWhen(
          data: (pois) =>
              pois.where((p) => p.id == widget.poiId).firstOrNull?.title,
          orElse: () => null,
        );
    final url =
        '${AppConstants.webAppUrl}/#/poi/${widget.poiId}?island=$islandId';
    Share.share(
      '${title ?? appL10n(context).poiFallbackTitle} — ${appL10n(context).audioGuideLower}\n$url',
    );
  }
}

class _PoiDetailContent extends ConsumerWidget {
  const _PoiDetailContent({
    required this.poi,
    required this.islandId,
    required this.theme,
    required this.scrollOffset,
    required this.bottomInset,
    this.heroFromFavorites = false,
    this.playerKey,
  });

  final Poi poi;
  final String islandId;
  final ThemeData theme;
  final ValueListenable<double> scrollOffset;
  final double bottomInset;

  /// Открыта ли страница из списка избранного: hero-полёт
  /// подхватывает тег ветки избранного (P1-4, 6-й проход).
  final bool heroFromFavorites;

  /// Ключ плеера в статье (D5: липкая панель аудио).
  final GlobalKey? playerKey;

  /// Тег hero-полёта кадра галереи: из избранного — 'fav-…',
  /// из главной и прочих мест — 'poi-image-…' (P1-4).
  String get _heroGalleryTag => heroFromFavorites
      ? 'fav-poi-image-$islandId-${poi.id}'
      : 'poi-image-$islandId-${poi.id}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Статья — СТРУКТУРОЙ блоков markdown (B3.4): подзаголовки h3,
    // списки, инлайновая типографика. Фолбэк — прежний текстовый
    // режим по poi.json description.
    final fullBlocksAsync = ref.watch(
      poiFullBlocksProvider((islandId: islandId, poiId: poi.id)),
    );

    final blocks = fullBlocksAsync.value;

    final displayText = poi.description;

    // V2 audit3-ui: раньше отсутствие статьи дало `SizedBox.shrink()` —
    // пользователь видел пустое место без объяснения. Теперь это явное
    // состояние с действием «Повторить»; два случая различаются:
    // БД недоступна вовсе и статьи в ней ещё нет.
    final dbAsync = ref.watch(dbLocationContentProvider(islandId));

    final category = poi.category;

    // Аудио-длительность и время чтения для мета-строки (B3.2):
    // «категория · аудио 6:33 · чтение ~3 мин».
    final audioMs = poi.audioMs;

    final l10n = appL10n(context);

    final audioLabel = audioMs != null && audioMs > 0
        ? l10n.audioDuration(formatDurationMs(audioMs))
        : null;

    final readingMinutes = _readingMinutes(displayText);
    final readingLabel =
        readingMinutes != null ? l10n.readingMinutes(readingMinutes) : null;

    // Скролл-события ловит ОДИН NotificationListener на странице
    // (в _PoiDetailPageState): события всплывают от ListView
    // сквозь вложенные виджеты, второй слушатель лишь дублировал
    // setState для заголовка шапки.
    //
    // Телефон: hero-галерея первой и без горизонтальных отступов
    // (edge-to-edge, параллакс), контент с отступами 16 px.
    // Широкий экран (B5): слева sticky-колонка «галерея + карта»,
    // справа — статья (текст ≤ 680 px, 16/1.65) и плеер.
    //
    // Раскладка меряется LayoutBuilder'ом по ДОСТУПНОЙ ширине:
    // жёсткие 440 px при окне 600–900 оставляли статье ~100 px
    // (P0-1, 5-й проход). Две колонки — от 900 px, левая колонка
    // = clamp(доступная * 0.42, 320, 440).
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;

        final wide = available >= 900;

        final leftWidth = (available * 0.42).clamp(320.0, 440.0);

    void openMap() {
      // Играющий трек не глушим (A3): мини-плеер продолжает
      // звучать на карте.
      context.go('/map?poi=${poi.id}&island=$islandId');
    }

    // ЕДИНАЯ мета-строка деталей (решение владельца): номер точки,
    // категория, аудио и чтение — пилюлями одного геометрии в ОДНОЙ
    // строке, справа у правого края — стрелка координат. Раньше
    // категория жила рядом НАД заголовком, а аудио/чтение — отдельной
    // строкой ПОД ним (две строки меты на одной странице).
    final metaLine = PoiMetaLine(
      numberLabel:
          poi.number != null ? l10n.poiPoint('${poi.number}') : null,
      categoryLabel:
          category != null ? poiCategoryLabelL10n(l10n, category) : null,
      islandId: islandId,
      poiId: poi.id,
      audioLabel: audioLabel,
      readingLabel: readingLabel,
      latitude: poi.latitude,
      longitude: poi.longitude,
    );

    // Заголовок всегда в одну строку: FittedBox уменьшает шрифт
    // вместо переноса (жалоба владельца: «Гемилер» уезжал на 2-ю).
    final title = DetailTitle(poiTitleForUi(context, poi));

    final articleStyle = AppText.bodyL.copyWith(
    );

    // Квизы из статьи (П6, 12-й проход): блоки :::quiz идут
    // карточками ПОД ExpandableText — интерактив не живёт в
    // TextSpan-потоке.
    final quizzes = blocks == null
        ? const <MdQuiz>[]
        : [for (final block in blocks) if (block is MdQuiz) block];

    // collapsedLines 10 (B3.1): 4 строки на странице, где текст —
    // главное, слишком мало.
    final article = blocks != null && blocks.isNotEmpty
        ? ExpandableText(
            blocks: blocks,
            collapsedLines: 10,
            style: articleStyle,
          )
        : displayText != null
            ? ExpandableText(
                text: displayText,
                collapsedLines: 10,
                style: articleStyle,
              )
            : fullBlocksAsync.isLoading
                // Пока статья ещё грузится это не «недоступно» — раздел
                // остаётся пустым, как и раньше.
                ? const SizedBox.shrink()
                : ArticleUnavailable(
                    dbUnavailable:
                        dbAsync is AsyncError || dbAsync is AsyncLoading,
                    onRetry: () {
                      // Инвалидируем и статью, и контент локации: именно
                      // последний мог не догрузиться при обрыве связи.
                      ref.invalidate(dbLocationContentProvider(islandId));
                      ref.invalidate(
                        poiFullBlocksProvider(
                          (islandId: islandId, poiId: poi.id),
                        ),
                      );
                    },
                  );

    final mapPreview = MapPreview(
      onTap: openMap,
      islandId: islandId,
      highlightPoiId: poi.id,
      height: 184,
    );

    // Плеер живёт в списке (не sticky): в конце прокрутки нижний
    // отступ оставляет его выше плавающих кнопок.
    final player = poi.audioPath != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AudioGuidePlayer(
                assetPath: poi.audioAssetPath(islandId),
                audioMs: poi.audioMs,
                wave: poi.wave,
                sentencePaths: poi.sentenceAssetPaths(islandId),
                sentenceDurations: poi.sentenceDurations(islandId),
                totalDuration: poi.audioMs == null
                    ? null
                    : Duration(milliseconds: poi.audioMs!),
              ),
              const SizedBox(height: AppSpace.s),
            ],
          )
        // B9: у точки без аудио блок плеера раньше просто
        // отсутствовал — честная тихая подпись вместо пустоты.
        : Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              l10n.poiNoAudio,
              style: AppText.caption.copyWith(
                letterSpacing: 0.3,
                color: AppPalette.of(context).onSurfaceMuted,
              ),
            ),
          );

    if (wide) {
      final screenHeight = MediaQuery.sizeOf(context).height;

      final galleryHeight = (screenHeight * 0.42).clamp(260.0, 360.0);

      final mapHeight = (screenHeight * 0.3).clamp(180.0, 260.0);

      // Ряд из двух колонок центрируется по горизонтали: на
      // широких экранах левая колонка зажата в 440, статья — в
      // 680, и без Center остаток ширины оставался справа —
      // контент прижимался к левому краю (баг владельца, web).
      final maxRowWidth = leftWidth + 20 + 680;

      return Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 12 + bottomInset),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxRowWidth),
            child: Row(
          key: const ValueKey('detail-wide-row'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: leftWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Sticky-колонка (B5): галерея-карточка со
                  // скруглением и карта под ней.
                  ImageGallery(
                    imagePaths: poi.imagePaths,
                    videoPath: poi.videoPath,
                    islandId: islandId,
                    height: galleryHeight,
                    borderRadius: AppRadius.capsule,
                    heroPlaceholder: true,
                    placeholderGlyph: poiCategoryGlyph(poi.category),
                    placeholderCaption: poi.category != null
                        ? '${poiCategoryLabelL10n(l10n, poi.category)} · ${l10n.photosLater}'
                        : l10n.photosLater,
                    semanticLabel: poiTitleForUi(context, poi),
                    heroTag: _heroGalleryTag,
                    // До 12 кадров в карусели (B3.6): длинные
                    // галереи листаются плохо, остальное — сетка
                    // «Все фото».
                    maxCarouselFrames: 12,
                  ),
                  const SizedBox(height: AppSpace.m),
                  MapPreview(
                    onTap: openMap,
                    islandId: islandId,
                    highlightPoiId: poi.id,
                    height: mapHeight,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            // Align ослабляет tight-констрейнт Expanded (P0-4, 6-й
            // проход): ConstrainedBox внутри Expanded — мёртвый
            // код, enforce зажимал maxWidth обратно до полной
            // ширины, и на 1600+ px строка текста растягивалась
            // на ~1000 px.
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    // Верх правой колонки — ниже плавающих кнопок
                    // «дерево»+«избранное» (top: 8, высота ~48):
                    // колонка доходит до правой кромки, и на
                    // 900–1100 px бейджи с заголовком попадали
                    // под кнопки (P0-5, 7-й проход).
                    padding: EdgeInsets.fromLTRB(
                      0,
                      64,
                      0,
                      148 + bottomInset,
                    ),
                    children: [
                      // N6-F3: notice о докачке языкового pack'а — и на
                      // широкой раскладке деталей точки.
                      const LanguagePackNotice(),
                      metaLine,
                      const SizedBox(height: AppSpace.s),
                      title,
                      const SizedBox(height: AppSpace.m),
                      // Ключ — для липкой панели аудио (D5).
                      KeyedSubtree(key: playerKey, child: player),
                      const SizedBox(height: AppSpace.s),
                      article,
                      for (final quiz in quizzes) ...[
                        const SizedBox(height: AppSpace.m),
                        QuizCard(quiz: quiz),
                      ],
                      const SizedBox(height: AppSpace.l),
                    ],
                  ),
                ),
              ),
            ),
          ],
            ),
          ),
        ),
      );
    }

    final hero = ParallaxHero(
      scrollOffset: scrollOffset,
      child: ImageGallery(
        imagePaths: poi.imagePaths,
        videoPath: poi.videoPath,
        islandId: islandId,
        height: kHeroHeight + kHeroOverscroll,
        visibleHeight: kHeroHeight,
        borderRadius: 0,
        bordered: false,
        heroPlaceholder: true,
        placeholderGlyph: poiCategoryGlyph(poi.category),
        placeholderCaption: poi.category != null
            ? '${poiCategoryLabelL10n(l10n, poi.category)} · ${l10n.photosLater}'
            : l10n.photosLater,
        semanticLabel: poiTitleForUi(context, poi),
        heroTag: _heroGalleryTag,
        // До 12 кадров в карусели (B3.6): длинные галереи
        // листаются плохо, остальное — сетка «Все фото».
        maxCarouselFrames: 12,
      ),
    );

    return ListView(

        // Нижний отступ больше высоты плавающих кнопок (52 px +
        // bottom: 12 + нижний жест-бар + запас), чтобы в конце
        // прокрутки плеер вставал выше них и не перекрывался.
        padding: EdgeInsets.only(bottom: 148 + bottomInset),

        children: [
          hero,
          ContentColumn(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, AppSpace.l, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // N6-F3: notice о докачке языкового pack'а — на всех
                  // поверхностях, не только на главной/в настройках.
                  const LanguagePackNotice(),
                  metaLine,
                  const SizedBox(height: AppSpace.s),
                  title,
                  const SizedBox(height: AppSpace.m),
                  // Плеер — сразу под заголовком, до карты и статьи
                  // (B3.1): ряд действий удалён, все действия живут
                  // в верхней выпадающей строке.
                  // Ключ — для липкой панели аудио (D5).
                  KeyedSubtree(key: playerKey, child: player),
                  const SizedBox(height: AppSpace.m),
                  mapPreview,
                  // V2 audit3-ui: секция статьи на странице ВСЕГДА — либо
                  // текст, либо честная плашка «Статья недоступна». Раньше
                  // при отсутствии текста весь блок исчезал молча.
                  const SizedBox(height: AppSpace.xl),
                  article,
                  for (final quiz in quizzes) ...[
                    const SizedBox(height: AppSpace.m),
                    QuizCard(quiz: quiz),
                  ],
                  const SizedBox(height: AppSpace.l),
                ],
              ),
            ),
          ),
        ],
      );
        },
    );
  }

}

/// Минуты чтения статьи (180 слов/мин, B3.2) или null —
/// текст форматируется в месте вызова через ARB («чтение ~3 мин»).
int? _readingMinutes(String? text) {
  if (text == null || text.isEmpty) {
    return null;
  }

  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

  if (words < 30) {
    return null;
  }

  final minutes = (words / 180).round();

  return minutes < 1 ? 1 : minutes;
}
