import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';

import '../../../../l10n/l10n.dart';
import '../../../../app/theme.dart';
import '../../../../core/utils/decode_size.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../features/content/models/region_catalog.dart';
import 'fullscreen_gallery.dart';
import 'image_placeholder.dart';
import 'photo_grid_sheet.dart';
import 'video_slide.dart';

export 'fullscreen_gallery.dart' show showFullscreenGallery;
export 'image_placeholder.dart' show ImagePlaceholder;
export 'photo_grid_sheet.dart' show showPhotoGridSheet;

/// Галерея фотографий точки интереса или маршрута.
///
/// Показывает все изображения POI в виде горизонтальной
/// карусели с индикатором страниц. Если фото нет или ассет
/// не загрузился — отображает [ImagePlaceholder].
///
/// [bordered] = false — полноэкранный hero-вариант без рамки
/// (для деталей POI/маршрута, галерея во всю ширину экрана).
class ImageGallery extends StatefulWidget {

  const ImageGallery({
    super.key,
    required this.imagePaths,
    required this.islandId,
    this.videoPath,
    this.height = 220,
    this.borderRadius = 16,
    this.bordered = true,
    this.visibleHeight,
    this.heroPlaceholder = false,
    this.placeholderGlyph,
    this.placeholderCaption,
    this.semanticLabel,
    this.heroTag,
    this.maxCarouselFrames,
  });


  final List<String> imagePaths;

  final String islandId;

  /// Путь к видеофайлу точки (в `images/<id>/`). Видео
  /// показывается последней страницей галереи, после фото.
  final String? videoPath;

  final double height;

  final double borderRadius;

  /// Рисовать ли хайрлайн-рамку вокруг галереи (в hero-режиме
  /// галерея прижата к кромке экрана — рамка не нужна).
  final bool bordered;

  /// Видимая высота галереи, если она выше клипа (параллакс hero
  /// в деталях: галерея 450 px в клипе 300 px, сдвиг −75 px в
  /// покое). Индикаторы (штамп, точки) позиционируются по
  /// видимой зоне — иначе они уезжают за пределы клипа и
  /// пользователь их не видит. `null` — галерея видна целиком.
  final double? visibleHeight;

  /// Пустой hero (нет фото) рисуется градиентным «бумажным»
  /// плейсхолдером с глифом категории (A6).
  final bool heroPlaceholder;

  /// Глиф категории POI для пустого hero-плейсхолдера.
  final String? placeholderGlyph;

  /// Подпись пустого hero-плейсхолдера (например, «Бухта · фото
  /// появятся позже»).
  final String? placeholderCaption;

  /// Название точки для семантики кадров («Фото 2 из 5: …»).
  final String? semanticLabel;

  /// Тег Hero-перехода для первого кадра: полёт фото из
  /// миниатюры списка в полноэкранный hero деталей (B7).
  final String? heroTag;

  /// Лимит кадров карусели (B3.6, 8-й проход): галереи длинных
  /// точек показывают первые N кадров, последний «слайд» —
  /// «Все фото (M)» с сеткой. `null` — без лимита (прежнее
  /// поведение).
  final int? maxCarouselFrames;


  @override
  State<ImageGallery> createState() => _ImageGalleryState();
}


class _ImageGalleryState extends State<ImageGallery> {

  int _current = 0;

  bool _hovered = false;

  final FocusNode _focusNode = FocusNode(
    debugLabel: 'ImageGallery',
  );

  final PageController _controller =
      PageController(keepPage: true);


  /// Кадры карусели: первые maxCarouselFrames фото (лимит B3.6).
  List<String> get carouselFrames {
    final max = widget.maxCarouselFrames;

    if (max == null || widget.imagePaths.length <= max) {
      return widget.imagePaths;
    }

    return widget.imagePaths.take(max).toList();
  }

  /// Есть ли плитка «Все фото (N)» в конце карусели.
  bool get _hasMoreTile =>
      widget.maxCarouselFrames != null &&
      widget.imagePaths.length > widget.maxCarouselFrames!;

  /// Число РЕАЛЬНЫХ кадров (D5, замечание Sonnet): фото + видео —
  /// как в полноэкранном просмотре. Плитка «Все фото» кадром не
  /// считается: раньше штамп показывал «13 / 13» при 12 фото и
  /// расходился с «N / M» фуллскрина.
  int get _realFrameCount =>
      widget.imagePaths.length + (widget.videoPath != null ? 1 : 0);

  /// Штамп для текущего слайда: ТОЛЬКО РЕАЛЬНЫЕ кадры карусели
  /// (`N / M`, M — фото+видео, как в фуллскрине). Виден ВСЕГДА —
  /// пользователь должен видеть, сколько у точки фото: одна
  /// фото или листать. Видео-слайд и плитка «Все фото» штампа
  /// не имеют (при maxCarouselFrames=12 и 20 фото плитка на
  /// индексе 12 получала «13 / 20»).
  String? get _stampLabel {
    if (_current >= carouselFrames.length || carouselFrames.isEmpty) {
      return null;
    }

    return '${_current + 1} / $_realFrameCount';
  }

  /// Общее число слайдов: кадры + видео (последней страницей) +
  /// плитка «Все фото».
  int get _pageCount =>
      carouselFrames.length +
      (widget.videoPath != null ? 1 : 0) +
      (_hasMoreTile ? 1 : 0);


  /// Touch-режим: нативные мобильные платформы и мобильный web
  /// (`defaultTargetPlatform` на web — ОС браузера). Свайпа
  /// достаточно, стрелки не показываем (B8).
  bool get _touchMode => switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.fuchsia =>
          true,
        _ => false,
      };


  @override
  void dispose() {
    _controller.dispose();

    _focusNode.dispose();

    super.dispose();
  }


  void _goToPage(int index) {

    if (index < 0 ||
        index >= _pageCount) {
      return;
    }

    final reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) == true;

    _controller.animateToPage(
      index,
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );

    setState(() {
      _current = index;
    });
  }

  /// Полноэкранный просмотр с зумом, счётчиком «N / M» и
  /// закрытием свайпом вниз (P1-2). Route на ROOT-навигаторе —
  /// поверх шелла и деталей; hero-полёт кадра работает на
  /// страницах деталей (тот же навигатор).
  ///
  /// A4 (11-й проход): из карусели открываются ВСЕ фото точки
  /// (не только кадры карусели до лимита) — счётчик «N / M»
  /// совпадает с сеткой «Все фото». Индекс кадра карусели —
  /// это и индекс в полном списке: кадры карусели — префикс.
  void _openFullscreen(int initialPage) {
    unawaited(
      showFullscreenGallery(
        context,
        imagePaths: widget.imagePaths,
        videoPath: widget.videoPath,
        islandId: widget.islandId,
        initialPage: initialPage,
        semanticLabel: widget.semanticLabel,
      ),
    );
  }


  @override
  Widget build(BuildContext context) {

    if (_pageCount == 0) {

      return ImagePlaceholder(
        height: widget.height,
        borderRadius: widget.borderRadius,
        hero: widget.heroPlaceholder,
        glyph: widget.heroPlaceholder ? widget.placeholderGlyph : null,
        message: widget.heroPlaceholder
            ? (widget.placeholderCaption ?? appL10n(context).photosNotAdded)
            : null,
      );
    }

    final indicatorShift =
        widget.visibleHeight == null || widget.visibleHeight! >= widget.height
            ? 0.0
            : (widget.height - widget.visibleHeight!) / 2;

    // Стрелки — только на десктопе: показываются при наведении
    // курсора или клавиатурном фокусе (B8).
    final showArrows = _pageCount > 1 && !_touchMode;

    final arrowsVisible = showArrows && (_hovered || _focusNode.hasFocus);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        focusNode: _focusNode,
        onFocusChange: (focused) {
          if (focused) setState(() {});
        },
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                () => _goToPage(_current - 1),
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                () => _goToPage(_current + 1),
          },
          child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: widget.bordered
            ? Border.all(color: AppPalette.of(context).sand, width: 1)
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(
              widget.bordered ? widget.borderRadius - 1 : 0,
            ),
            child: SizedBox(
              height: widget.height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    controller: _controller,
                    itemCount: _pageCount,
                    scrollBehavior: const MaterialScrollBehavior().copyWith(
                      dragDevices: {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.stylus,
                        PointerDeviceKind.trackpad,
                      },
                    ),
                    onPageChanged: (index) {

                      setState(() {
                        _current = index;
                      });
                    },
                    itemBuilder: (context, index) {
                      // Пункт 9 (замечания Sonnet): единый выбор типа
                      // слайда — фото / видео / плитка «Все фото» —
                      // без двух повторяющихся проверок видео-слайда.
                      final tileIndex = carouselFrames.length +
                          (widget.videoPath != null ? 1 : 0);

                      if (index >= tileIndex) {
                        return GestureDetector(
                          onTap: () => showPhotoGridSheet(
                            context,
                            imagePaths: widget.imagePaths,
                            islandId: widget.islandId,
                            semanticLabel: widget.semanticLabel,
                          ),
                          child: Semantics(
                            button: true,
                            label: appL10n(context)
                                .allPhotosSemantics(widget.imagePaths.length),
                            child: _AllPhotosTile(
                              total: widget.imagePaths.length,
                            ),
                          ),
                        );
                      }

                      if (index >= carouselFrames.length) {
                        return VideoSlide(
                          assetPath: '${locationAssetBase(widget.islandId)}'
                              '/images/${widget.videoPath}',
                          borderRadius: widget.borderRadius,
                          active: index == _current,
                        );
                      }

                      final label = appL10n(context).photoCounter(
                          index + 1,
                          _realFrameCount > 0 ? _realFrameCount : 1,
                        ) +
                        (widget.semanticLabel != null
                            ? ': ${widget.semanticLabel}'
                            : '');

                      final imagePath =
                          '${locationAssetBase(widget.islandId)}'
                          '/images/${carouselFrames[index]}';

                      final photo = Builder(
                        builder: (context) => Semantics(
                          button: true,
                          label: label,
                          child: GestureDetector(
                          onTap: () => _openFullscreen(index),
                          child: Image.asset(
                          imagePath,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          semanticLabel: label,
                          // Слайд галереи не шире экрана: не декодируем
                          // полноразмерные фото (~1200 px) без нужды.
                          cacheWidth: decodeWidthPx(
                            context,
                            MediaQuery.sizeOf(context).width,
                            oversample: 1,
                          ),
                          // Плавное появление кадра + скелетон вместо
                          // пустоты, пока кадр декодируется.
                          frameBuilder: skeletonFrameBuilder,
                          errorBuilder: (context, error, stack) {

                            return ImagePlaceholder(
                              height: widget.height,
                              borderRadius: widget.borderRadius,
                            );
                          },
                        ),
                        ),
                        ),
                      );

                      // Первый кадр участвует в Hero-полёте из
                      // миниатюры списка (B7). Shuttle-строитель
                      // рисует фото cover-ом: полёт не зависит от
                      // клипов галереи (OverflowBox параллакса).
                      if (index == 0 && widget.heroTag != null) {
                        return Hero(
                          tag: widget.heroTag!,
                          flightShuttleBuilder:
                              (flightContext, animation, direction,
                                  fromHeroContext, toHeroContext) {
                            return Image.asset(
                              imagePath,
                              fit: BoxFit.cover,
                              cacheWidth: decodeWidthPx(
                                flightContext,
                                MediaQuery.sizeOf(flightContext).width,
                                oversample: 1,
                              ),
                            );
                          },
                          child: photo,
                        );
                      }

                      return photo;
                    },
                  ),

                  // Штамп «N / M» — всегда виден: пользователь
                  // должен знать, сколько фото у точки (одна
                  // фото или листать; у одиночного — «1 / 1»).
                  // Счёт — по РЕАЛЬНЫМ кадрам (D5), плитка «Все
                  // фото» штампа не имеет.
                  //
                  // Левый НИЖНИй угол: вверху слева живёт кнопка
                  // «назад» страницы деталей — штамп наезжал на
                  // неё и перекрывал тап (замечание владельца).
                  if (_stampLabel != null)
                    Positioned(
                      left: 12,
                      bottom: 10 + indicatorShift,
                      // Штамп — визуальный дубль semanticLabel кадра
                      // («Фото 1 из 20: …»): из семантики убран,
                      // чтобы TalkBack не читал «1 слэш 20» (D3).
                      child: ExcludeSemantics(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.scrimInk.withValues(alpha: 0.66),
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          _stampLabel!,
                          style: AppText.label.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: AppColors.onScrim,
                          ),
                        ),
                      ),
                      ),
                    ),

                  if (showArrows) ...[

                    GalleryNavArrow(
                      tooltip: appL10n(context).prevPhoto,
                      icon: LucideIcons.chevronLeft,
                      visible: arrowsVisible,
                      onPressed:
                          _current > 0 ? () => _goToPage(_current - 1) : null,
                    ),

                    GalleryNavArrow(
                      tooltip: appL10n(context).nextPhoto,
                      icon: LucideIcons.chevronRight,
                      visible: arrowsVisible,
                      onPressed: _current < _pageCount - 1
                          ? () => _goToPage(_current + 1)
                          : null,
                    ),
                  ],

                  // Точки-индикатор: прогресс листания для 2–8
                  // кадров (дальше ряд не читается — позицию
                  // показывает всегда видимый штамп «N / M»). У
                  // галереи с видео последняя точка — значок
                  // «видео» (P1-2).
                  if (_pageCount > 1 && _pageCount <= 8)

                    Positioned(
                      bottom: 10 + indicatorShift,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.scrimInk.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: widget.videoPath != null
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Точек — сколько кадров в
                                    // КАРУСЕЛИ (A3, 11-й проход):
                                    // раньше счёт шёл по всем фото
                                    // точки, и при лимите
                                    // maxCarouselFrames значок
                                    // «видео» подсвечивался не на
                                    // своей странице.
                                    for (var i = 0;
                                        i < carouselFrames.length;
                                        i++)
                                      _GalleryDot(
                                        key: ValueKey('gallery-dot-$i'),
                                        active: _current == i,
                                      ),
                                    const SizedBox(width: 4),
                                    _GalleryVideoDot(
                                      key: const ValueKey('gallery-video-dot'),
                                      active:
                                          _current == carouselFrames.length,
                                    ),
                                  ],
                                )
                              : SmoothPageIndicator(
                                  controller: _controller,
                                  count: _pageCount,
                                  effect: WormEffect(
                                    activeDotColor: AppColors.onScrim,
                                    dotColor:
                                        AppColors.onScrim.withValues(alpha: 0.46),
                                    dotHeight: 5,
                                    dotWidth: 5,
                                    radius: 3,
                                    spacing: 4,
                                  ),
                                ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
          ),
        ),
      ),
    );
  }
}


/// Плитка «Все фото (N)» — последний слайд карусели длинной
/// галереи (B3.6, 8-й проход): «бумажный» фон, глиф сетки и
/// число кадров; тап открывает сетку со всеми кадрами.
class _AllPhotosTile extends StatelessWidget {
  const _AllPhotosTile({required this.total});

  final int total;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppPalette.of(context).sandLight,
            AppPalette.of(context).sand.withValues(alpha: 0.55),
          ],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              // B2: роль палитры — ночью тёмная плашка, а не
              // светлый card.
              color:
                  AppPalette.of(context).surfaceRaised.withValues(alpha: 0.85),
              shape: BoxShape.circle,
              border: Border.all(
                color: AppPalette.of(context).sand.withValues(alpha: 0.9),
              ),
            ),
            child: Icon(
              LucideIcons.grid3x3,
              size: 24,
              // B2: роль палитры вместо светлой depth.
              color: AppPalette.of(context).info,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            appL10n(context).allPhotos,
            style: AppText.chip.copyWith(
                  color: AppPalette.of(context).onSurface,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            // Склонение (A2, 11-й проход): «21 кадр» вместо
            // «21 кадров».
            appL10n(context).framesCount(total),
            style: AppText.label.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: AppPalette.of(context).onSurfaceMuted,
                ),
          ),
        ],
      ),
    );
  }
}

/// Точка-индикатор галереи с видео: единый ряд обычных точек,
/// последняя — значок «видео» (P1-2).
class _GalleryDot extends StatelessWidget {
  const _GalleryDot({super.key, required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) == true;

    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      curve: AppMotion.curve,
      width: active ? 16 : 5,
      height: 5,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: active ? AppColors.onScrim : AppColors.onScrim.withValues(alpha: 0.46),
        borderRadius: BorderRadius.circular(AppRadius.mini),
      ),
    );
  }
}

class _GalleryVideoDot extends StatelessWidget {
  const _GalleryVideoDot({super.key, required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) == true;

    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      curve: AppMotion.curve,
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: active ? AppColors.onScrim : AppColors.onScrim.withValues(alpha: 0.46),
        shape: BoxShape.circle,
      ),
      child: Icon(
        LucideIcons.play,
        size: 9,
        color: active
            ? AppColors.scrimInk
            : AppColors.onScrim,
      ),
    );
  }
}

