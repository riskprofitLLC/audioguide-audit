import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:island_guide/features/content/presentation/widgets/quiz_card.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../app/overlay_tracker.dart' show FullAudioSurface;
import '../../../../app/theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../l10n/l10n.dart';
import '../../../../core/utils/back_home.dart';
import '../../../../core/utils/format.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/widgets.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/detail_title.dart';
import '../../../../core/widgets/scroll_notification_filter.dart';
import '../../../../features/audio/presentation/widgets/audio_guide_player.dart';
import '../../../../features/audio/presentation/widgets/track_state.dart';
import '../../../../features/audio/providers/audio_player_provider.dart';
import '../../../../features/content/presentation/widgets/image_gallery.dart';
import '../../../../features/content/providers/content_providers.dart';
import '../../../../features/content/services/db_content_service.dart';
import '../../../../features/favorites/providers/favorites_providers.dart';
import '../../../../features/map/presentation/widgets/map_controls_hover_lock.dart';
import '../../../../features/map/presentation/widgets/map_preview.dart';
import '../../../../features/map/presentation/widgets/weather_sheet.dart';
import '../../../../features/navigation/presentation/tree_navigation_button.dart';
import '../../../../features/navigation/presentation/tree_navigation_sheet.dart';
import '../../../../features/poi/models/poi.dart';
import '../../../../features/poi/utils/poi_category.dart';
import '../../../../features/poi/utils/poi_title.dart';
import '../../../../features/poi/utils/poi_web_url.dart';
import '../../../../features/qr/qr_code_sheet.dart' show qrShareFileName, showPoiQrCodeSheet;
import '../../../../features/settings/providers/listened_providers.dart';
import '../../../../features/settings/providers/settings_providers.dart';
import '../../../../features/settings/presentation/widgets/language_pack_notice.dart';
import '../../../../features/weather/providers/weather_providers.dart';
import '../../../../core/services/analytics.dart';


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
  void dispose() {
    // Трек, запущенный на этой странице, НЕ останавливаем (A3,
    // 9-й проход): мини-плеер подхватывает его на любом экране,
    // остановка — только явная (крестик пилюли, шторка «Сейчас
    // играет», закрытие шторки POI на карте).
    _scrollOffset.dispose();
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
                  child: _PoiStickyAudioBar(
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
      builder: (sheetContext) => _PoiWeatherSheetBody(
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

/// Высота видимой части hero-галереи.
const double _heroHeight = 300;

/// Запас высоты gallery-контента для параллакса: внутренний
/// блок выше клипа, поэтому при трансляции не возникает щелей.
const double _heroOverscroll = 150;

/// Полноэкранная hero-галерея с параллаксом.
///
/// Галерея занимает всю ширину и «уходит» под статус-бар;
/// при прокрутке внутренний контент смещается медленнее
/// списка — фото как будто лежит глубже страницы. Трансляция
/// выполняется только внутри этого виджета: остальной экран
/// не перестраивается.
class ParallaxHero extends StatelessWidget {
  const ParallaxHero({
    super.key,
    required this.child,
    required this.scrollOffset,
    this.height = _heroHeight,
    this.overscroll = _heroOverscroll,
    this.bottomRadius = AppRadius.capsule,
    this.topRadius = 0,
  });

  final Widget child;

  final ValueListenable<double> scrollOffset;

  final double height;

  final double overscroll;

  final double bottomRadius;

  /// Скругление верхних углов — для десктопного варианта,
  /// когда галерея стоит блоком по центру, а не во всю ширину.
  final double topRadius;

  @override
  Widget build(BuildContext context) {
    final innerHeight = height + overscroll;

    final radius = topRadius > 0
        ? BorderRadius.vertical(
            top: Radius.circular(topRadius),
            bottom: Radius.circular(bottomRadius),
          )
        : BorderRadius.vertical(
            bottom: Radius.circular(bottomRadius),
          );

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: scrollOffset,
              builder: (context, offset, child) {
                // В покое показана середина внутреннего блока;
                // при прокрутке контент «плывёт» вниз (медленнее
                // списка), clamp не даёт вылезти щели при оттяжке.
                final dy = (-overscroll / 2 + offset * 0.42)
                    .clamp(-overscroll / 2, 0.0);
                return Transform.translate(
                  offset: Offset(0, dy),
                  child: child,
                );
              },
              child: OverflowBox(
                // Внутренний блок выше клипа — OverflowBox даёт
                // ему жить за пределами констрейнтов, лишнее
                // срезается родительским ClipRRect.
                alignment: Alignment.topCenter,
                minHeight: innerHeight,
                maxHeight: innerHeight,
                child: child,
              ),
            ),

            // Скрим сверху: светлые значки статус-бара и
            // плавающие кнопки читаются поверх любого фото.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, 0.45],
                      colors: [
                        AppColors.scrimInk.withValues(alpha: 0.34),
                        AppColors.scrimInk.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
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
    final metaLine = _PoiMetaLine(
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
                : _ArticleUnavailable(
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
        height: _heroHeight + _heroOverscroll,
        visibleHeight: _heroHeight,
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

/// Зазор между пилюлями единой меты-строки деталей.
const double _kMetaGap = AppSpace.xs;

/// Веса сжатия пилл при дефиците ширины: категория сжимается
/// охотнее всего (её подпись самая длинная), номер точки — менее.
const int _kNumberFlex = 1;

const int _kCategoryFlex = 3;

const int _kAudioFlex = 2;

const int _kReadingFlex = 2;

/// ЕДИНАЯ мета-строка деталей POI (решение владельца): номер точки,
/// категория, аудио и чтение — пилюлями ОДНОГО геометрии
/// ([AppBadge]) в ОДНОЙ строке; справа у правого края — стрелка
/// раскрытия координат с копированием.
///
/// Раньше было ДВЕ строки меты: бейджи (номер + категория) над
/// заголовком и чипы «аудио · чтение» под ним. Теперь всё в одной
/// строке без переносов.
class _PoiMetaLine extends ConsumerStatefulWidget {
  const _PoiMetaLine({
    required this.numberLabel,
    required this.categoryLabel,
    required this.islandId,
    required this.poiId,
    required this.audioLabel,
    required this.readingLabel,
    required this.latitude,
    required this.longitude,
  });

  /// «Точка N» — номер точки на маршруте (null у внемаршрутных).
  final String? numberLabel;

  /// Человекочитаемая категория (null у точки без категории).
  final String? categoryLabel;

  final String islandId;

  final String poiId;

  final String? audioLabel;

  final String? readingLabel;

  final double latitude;

  final double longitude;

  @override
  ConsumerState<_PoiMetaLine> createState() => _PoiMetaLineState();
}

class _PoiMetaLineState extends ConsumerState<_PoiMetaLine> {
  bool _coordsVisible = false;

  @override
  Widget build(BuildContext context) {
    // «Прослушано» (D5): галочка в пилюле аудио вместо наушников,
    // когда точка уже была дослушана до 80%.
    final listened = ref
        .watch(listenedSetProvider)
        .contains('${widget.islandId}/${widget.poiId}');

    final l10n = appL10n(context);

    // Пилюли одного геометрии с бейджем категории: одна высота,
    // один радиус, один ряд — строка читается как единая мета.
    final slots = <Widget>[
      if (widget.numberLabel != null)
        _MetaPill(
          label: widget.numberLabel!,
          variant: AppBadgeVariant.info,
          flex: _kNumberFlex,
        ),
      if (widget.categoryLabel != null)
        _MetaPill(
          label: widget.categoryLabel!,
          flex: _kCategoryFlex,
        ),
      if (widget.audioLabel != null)
        _MetaPill(
          label: listened
              ? '${widget.audioLabel} · ${l10n.listenedSuffix}'
              : widget.audioLabel!,
          icon: listened ? Icons.check : LucideIcons.headphones,
          flex: _kAudioFlex,
        ),
      if (widget.readingLabel != null)
        _MetaPill(
          label: widget.readingLabel!,
          icon: LucideIcons.clock,
          flex: _kReadingFlex,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          // Ключ сохранён от прежнего ряда бейджей: на него
          // опираются тесты перекрытия и единственности категории.
          key: const ValueKey('detail-badges'),
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Пилюли живут во ВЛОЖЕННОЙ строке внутри Expanded:
            // при широкой колонке они берут натуральную ширину, а
            // стрелка всё равно у правого края. У конструкции со
            // Spacer оставался мёртвый зазор — Spacer забирал свою
            // долю flex, а сэкономленное пилюлями не перераспределялось.
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < slots.length; i++) ...[
                      if (i > 0) const SizedBox(width: _kMetaGap),
                      slots[i],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: _kMetaGap),
            _MoreButton(
              expanded: _coordsVisible,
              onTap: () => setState(() => _coordsVisible = !_coordsVisible),
            ),
          ],
        ),
        if (_coordsVisible)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _CoordsRow(
              latitude: widget.latitude,
              longitude: widget.longitude,
            ),
          ),
      ],
    );
  }
}

/// Пилюля единой меты-строки деталей: [AppBadge] того же геометрии,
/// что бейдж категории, обёрнутый в [Flexible] — при нехватке места
/// подпись режется эллипсисом, ряд не переносится и не переполняется.
class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.label,
    this.icon,
    this.variant = AppBadgeVariant.sand,
    this.flex = 1,
  });

  final String label;

  final IconData? icon;

  final AppBadgeVariant variant;

  /// Вес сжатия при дефиците ширины строки.
  final int flex;

  @override
  Widget build(BuildContext context) {
    return Flexible(
      flex: flex,
      child: AppBadge(label: label, icon: icon, variant: variant),
    );
  }
}

/// Кнопка-стрелка «Подробнее» (координаты).
class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.expanded, required this.onTap});

  final bool expanded;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: expanded
          ? appL10n(context).hideCoords
          : appL10n(context).coordsTitle,
      child: SizedBox(
        width: 44,
        height: 44,
        child: IconButton(
          padding: EdgeInsets.zero,
          tooltip: expanded
              ? appL10n(context).hideCoords
              : appL10n(context).coordsTitle,
          onPressed: onTap,
          icon: Icon(
            expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
            size: 18,
            color: AppPalette.of(context).onSurfaceMuted,
          ),
        ),
      ),
    );
  }
}

/// Строка координат с кнопкой «Скопировать».
class _CoordsRow extends StatelessWidget {
  const _CoordsRow({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;

  final double longitude;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final coords =
        '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

    return Row(
      children: [
        Expanded(
          child: Text(
            coords,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
              color: AppPalette.of(context).onSurfaceMuted,
            ),
          ),
        ),
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: coords));

            showAppSnackBar(context, appL10n(context).coordsCopied);
          },
          icon: const Icon(LucideIcons.copy, size: 14),
          label: Text(appL10n(context).copy),
        ),
      ],
    );
  }
}


/// Тело шторки «Погода в этом месте»: запрос по координатам
/// самой точки. Первый показ берёт кеш (TTL 30 минут), кнопка
/// «Обновить» принудительно перезапрашивает API.
class _PoiWeatherSheetBody extends ConsumerStatefulWidget {
  const _PoiWeatherSheetBody({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;

  final double longitude;

  @override
  ConsumerState<_PoiWeatherSheetBody> createState() =>
      _PoiWeatherSheetBodyState();
}

class _PoiWeatherSheetBodyState extends ConsumerState<_PoiWeatherSheetBody> {
  /// Счётчик обновлений: рост создаёт новый инстанс
  /// [poiWeatherProvider] — перезапрос мимо кеша.
  int _refreshGen = 0;

  @override
  Widget build(BuildContext context) {
    final point = (
      lat: widget.latitude,
      lng: widget.longitude,
      gen: _refreshGen,
    );

    final weatherAsync = ref.watch(poiWeatherProvider(point));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        weatherAsync.when(
          loading: () => Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: AppSpace.s),
                Text(appL10n(context).weatherLoading),
              ],
            ),
          ),
          error: (error, _) => _unavailable(context),
          data: (weather) => weather == null
              ? _unavailable(context)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WeatherSheet(weather: weather),
                  ],
                ),
        ),
        const SizedBox(height: AppSpace.s),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _refreshGen++),
            icon: const Icon(LucideIcons.refreshCw, size: 16),
            label: Text(appL10n(context).refresh),
          ),
        ),
      ],
    );
  }

  /// Нет сети или API не ответил: погода — онлайн-обогащение.
  Widget _unavailable(BuildContext context) {
    return StatePlaceholder(
      compact: true,
      icon: LucideIcons.cloudOff,
      title: appL10n(context).weatherUnavailable,
      description: appL10n(context).weatherUnavailableDesc,
    );
  }
}

/// Липкая панель аудио страницы POI (D5, замечание Sonnet):
/// когда плеер статьи уехал за верх экрана, управление остаётся
/// под пальцем — play/pause и время на «стеклянной» пилюле.
///
/// Показывается ТОЛЬКО пока звучит (или на паузе) трек ЭТОЙ
/// точки: глобальный мини-плеер на своей странице скрыт, а
/// панель не конкурирует с HomeButton (right:12 — панель
/// кончается на 76).
class _PoiStickyAudioBar extends ConsumerStatefulWidget {
  const _PoiStickyAudioBar({
    required this.assetPath,
    this.sentencePaths = const [],
    this.sentenceDurations,
    this.totalDuration,
  });

  /// Ассет трека этой точки.
  final String assetPath;

  /// Файлы-предложения трека (посегментная озвучка).
  final List<String> sentencePaths;

  /// Длительности предложений из языкового пакета (M11).
  final List<Duration?>? sentenceDurations;

  /// Точная длительность трека из poi.json.
  final Duration? totalDuration;

  @override
  ConsumerState<_PoiStickyAudioBar> createState() =>
      _PoiStickyAudioBarState();
}

class _PoiStickyAudioBarState extends ConsumerState<_PoiStickyAudioBar> {
  bool _playing = false;

  Duration? _position;

  Duration? _duration;

  /// Смена файла: панель привязана к треку ЭТОЙ точки (баг 5,
  /// замечания Sonnet) — при старте другого файла она исчезает,
  /// при возврате — появляется снова.
  String? _file;

  late final TrackStateWatcher _track;

  /// Панель — тоже поверхность большого плеера этого трека: пока она
  /// на экране, мини-плеер молчит (TASK MINI-PLAYER-DUP, рецидив:
  /// плеер статьи мог уйти из реестра, а панель остаться).
  late final FullAudioSurface _fullAudioSurface;

  @override
  void initState() {
    super.initState();

    _fullAudioSurface = FullAudioSurface(widget.assetPath);

    _track = TrackStateWatcher(
      service: ref.read(audioPlayerServiceProvider),
      onUpdate: _onTrackUpdate,
    );

    _syncFromTrack();
  }

  void _onTrackUpdate() {
    if (!mounted) {
      return;
    }

    _syncFromTrack();

    setState(() {});
  }

  void _syncFromTrack() {
    _playing = _track.playing;

    _position = _track.position;

    _duration = _track.duration;

    _file = _track.currentFile;
  }

  @override
  void dispose() {
    _fullAudioSurface.close();

    _track.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Точка перестала звучать (стоп/другой трек) — панель тихо
    // исчезает, не перекрывая контент. Живой файл — из вотчера
    // (баг 5): подписка на currentFileStream, а не снапшот.
    if (_file != widget.assetPath) {
      return const SizedBox.shrink();
    }

    final position = _position ?? Duration.zero;

    final duration = _duration;

    final timeLabel = duration == null || duration <= Duration.zero
        ? formatDuration(position)
        : '${formatDuration(position)} / ${formatDuration(duration)}';

    final palette = AppPalette.of(context);

    return FloatingPill(
      tone: FloatingPillTone.info,
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
      leading: Semantics(
        button: true,
        label: _playing ? appL10n(context).pause : appL10n(context).listen,
        child: IconButton(
          onPressed: () => toggleTrackPlayback(
            context,
            ref,
            playing: _playing,
            assetPath: widget.assetPath,
            sentencePaths: widget.sentencePaths,
            sentenceDurations: widget.sentenceDurations,
            totalDuration: widget.totalDuration,
          ),
          icon: Icon(
            _playing ? LucideIcons.pause : LucideIcons.play,
            size: 18,
            color: palette.onSurface,
          ),
          style: IconButton.styleFrom(
            backgroundColor: palette.sandLight,
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
          ),
        ),
      ),
      gap: 8,
      child: Text(
        timeLabel,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: palette.onSurface,
            ),
      ),
    );
  }
}

/// Статья недоступна: честное состояние вместо молча пустой страницы
/// (V2 audit3-ui). Единый каркас [StatePlaceholder] с действием
/// «Повторить» — инвалидация провайдера перечитывает БД.
class _ArticleUnavailable extends StatelessWidget {
  const _ArticleUnavailable({
    required this.dbUnavailable,
    required this.onRetry,
  });

  /// true — БД недоступна вовсе (ошибка/загрузка), false — ответ пришёл,
  /// но статьи для этой точки в нём нет.
  final bool dbUnavailable;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);

    return StatePlaceholder(
      icon: LucideIcons.fileText,
      title: l10n.poiArticleUnavailable,
      description: l10n.poiArticleUnavailableHint,
      actions: [
        FilledButton(
          onPressed: onRetry,
          child: Text(l10n.retry),
        ),
      ],
    );
  }
}
