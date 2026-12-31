import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../../../../l10n/l10n.dart';
import '../../../../app/overlay_tracker.dart';
import '../../../../app/theme.dart';
import '../../../../features/content/models/region_catalog.dart';
import 'video_slide.dart';

/// Открывает полноэкранный зум-просмотр фотографий (B3.6, 8-й
/// проход) на ROOT-навигаторе. Используется и галереей-каруселью,
/// и сеткой «Все фото».
///
/// A3 (10-й проход): просмотр регистрируется в
/// [modalSheetOpenCount] — пилюля мини-плеера живёт НАД
/// Navigator'ом и иначе рисуется поверх чёрного просмотра,
/// перекрывая подпись атрибуции фото.
Future<void> showFullscreenGallery(
  BuildContext context, {
  required List<String> imagePaths,
  required String islandId,
  String? videoPath,
  int initialPage = 0,
  String? semanticLabel,
}) {
  // Мини-плеер прячет пилюлю на время модальной поверхности.
  modalSheetOpenCount.value++;

  final parentId = ActiveModalScope.maybeIdOf(context);

  // TASK V/R2a: просмотр — единственная модальная поверхность
  // приложения на КОРНЕВОМ навигаторе. Чужая открытая шторка
  // гасится ДО push и её закрывание ЖДЁТСЯ: push в навигатор с
  // незавершённой анимацией pop отменяет pop — обе поверхности
  // остаются в дереве (эталон — showAppBottomSheet).
  final pendingClose = closeUnrelatedModalSurfaces(parentId);

  // Открытие просмотра — после того, как чужие поверхности ушли.
  // Регистрация внутри локальной функции и в try/catch:
  // синхронный throw (контекст без Navigator) не оставляет
  // счётчик поднятым — пилюля мини-плеера пряталась бы навсегда.
  void openGallery() {
    int? surfaceId;

    try {
      final navigator = Navigator.of(context, rootNavigator: true);

      final id = registerModalSurface(parentId, navigator);
      surfaceId = id;

      navigator
          .push(
            PageRouteBuilder<void>(
              opaque: false,
              transitionDuration: AppMotion.normal,
              pageBuilder: (context, animation, secondaryAnimation) {
                return FadeTransition(
                  opacity: CurvedAnimation(
                    parent: animation,
                    curve: AppMotion.curve,
                  ),
                  child: ActiveModalScope(
                    surfaceId: id,
                    child: _FullscreenGallery(
                      imagePaths: imagePaths,
                      videoPath: videoPath,
                      islandId: islandId,
                      initialPage: initialPage,
                      semanticLabel: semanticLabel,
                    ),
                  ),
                );
              },
            ),
          )
          .whenComplete(() {
            modalSheetOpenCount.value--;

            endSingleModalSurface(id);
          });
    } catch (_) {
      modalSheetOpenCount.value--;

      if (surfaceId != null) {
        endSingleModalSurface(surfaceId);
      }

      rethrow;
    }
  }

  if (pendingClose == null) {
    openGallery();

    return Future<void>.value();
  }

  return pendingClose.then((_) {
    if (!context.mounted) {
      modalSheetOpenCount.value--;

      return;
    }

    openGallery();
  });
}


/// Стрелка навигации по галерее: белая иконка на
/// тёмном полупрозрачном квадратике. На десктопе появляется
/// при наведении/фокусе (плавная прозрачность, вне hover
/// тапы игнорируются), на touch платформах не показывается
/// вовсе — достаточно свайпа (B8).
class GalleryNavArrow extends StatelessWidget {

  const GalleryNavArrow({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.visible = true,
  });


  final String tooltip;

  final IconData icon;

  final VoidCallback? onPressed;

  /// Показана ли стрелка (hover/фокус на десктопе).
  final bool visible;


  @override
  Widget build(BuildContext context) {

    return Positioned(
      top: 0,
      bottom: 0,
      left: icon == LucideIcons.chevronLeft ? 8 : null,
      right: icon == LucideIcons.chevronRight ? 8 : null,
      child: Center(
        child: AnimatedOpacity(
          // C4: Reduce Motion — стрелки появляются без фейда.
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : AppMotion.fast,
          curve: AppMotion.curve,
          opacity: visible ? 1 : 0,
          child: IgnorePointer(
            ignoring: !visible,
            child: Semantics(
              button: true,
              label: tooltip,
              child: GestureDetector(
                onTap: onPressed,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.scrimInk.withValues(alpha: 0.42),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: onPressed == null
                        ? AppColors.onScrim.withValues(alpha: 0.4)
                        : AppColors.onScrim,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// Полноэкранный просмотр фотографий (P1-2): зум щипком
/// (InteractiveViewer), счётчик «N / M», закрытие кнопкой и
/// СВАЙПОМ ВНИЗ (Listener — вне арены жестов: PageView и
/// InteractiveViewer не мешают), hero-полёт кадра на
/// страницах деталей.
class _FullscreenGallery extends StatefulWidget {
  const _FullscreenGallery({
    required this.imagePaths,
    required this.islandId,
    this.videoPath,
    required this.initialPage,
    this.semanticLabel,
  });

  final List<String> imagePaths;

  final String islandId;

  final String? videoPath;

  final int initialPage;

  final String? semanticLabel;

  @override
  State<_FullscreenGallery> createState() => _FullscreenGalleryState();
}

class _FullscreenGalleryState extends State<_FullscreenGallery> {
  late final PageController _controller;

  int _current = 0;

  /// Увеличена ли ТЕКУЩАЯ страница. Каждая страница держит свой
  /// TransformationController (P0-9, 6-й проход): раньше один
  /// контроллер на все страницы — при зуме соседние кадры во
  /// время свайпа получали тот же масштаб.
  bool _currentPageZoomed = false;

  /// Накопленный свайп вниз (закрытие) и вбок (для отсечки
  /// горизонтального свайпа страниц).
  double _dragDy = 0;

  double _dragDx = 0;

  /// Активные указатели на экране.
  final Set<int> _activePointers = {};

  /// Основной (первый) указатель: закрытие отслеживает только
  /// его — вторая точка касания означает щипок, а не свайп
  /// (P0-4, 7-й проход).
  int? _primaryPointer;

  /// Было второе касание: до подъёма ПОСЛЕДНЕГО пальца закрытие
  /// запрещено — раньше суммарная dy двух пальцев щипка
  /// закрывала просмотр на 1× без всякого зума.
  bool _multiTouch = false;

  int get _pageCount =>
      widget.imagePaths.length + (widget.videoPath != null ? 1 : 0);

  /// Touch-режим (как в основной галерее): стрелки и hover
  /// не нужны, свайп достаточен (A7, 8-й проход).
  bool get _touchMode => switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.fuchsia =>
          true,
        _ => false,
      };

  /// Показывать стрелки (десктоп: по hover).
  bool _hovered = false;

  /// Переключение страницы (клавиши ←/→ и стрелки на десктопе,
  /// A7). Увеличенный кадр не листается — как и свайпом (P0-9).
  void _goToPage(int index) {
    if (index < 0 || index >= _pageCount || _currentPageZoomed) {
      return;
    }

    _controller.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  void initState() {
    super.initState();

    _current = widget.initialPage;

    _controller = PageController(initialPage: widget.initialPage);
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  /// Отчёт зума активной страницы: может прийти прямо в момент
  /// перестроения родителя (didUpdateWidget страницы при смене
  /// активной) — setState в build-фазе нельзя, планируем после
  /// кадра.
  void _onActiveZoomChanged(bool zoomed) {
    if (zoomed == _currentPageZoomed) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && zoomed != _currentPageZoomed) {
        setState(() {
          _currentPageZoomed = zoomed;
        });
      }
    });
  }

  void _onPointerDown(PointerDownEvent event) {
    _activePointers.add(event.pointer);

    if (_primaryPointer == null) {
      _primaryPointer = event.pointer;

      _dragDy = 0;

      _dragDx = 0;

      return;
    }

    // Вторая точка касания: это щипок, а не свайп — накопление
    // сбрасываем и запрещаем закрытие до последнего up.
    _multiTouch = true;

    final hadDrag = _dragDy != 0;

    _dragDy = 0;

    _dragDx = 0;

    if (hadDrag) {
      setState(() {});
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_currentPageZoomed ||
        _multiTouch ||
        event.pointer != _primaryPointer) {
      return;
    }

    _dragDy += event.delta.dy;

    _dragDx += event.delta.dx;

    if (_dragDy > 0 && _dragDy > _dragDx.abs()) {
      setState(() {});
    }
  }

  void _onPointerEnd(PointerEvent event) {
    _activePointers.remove(event.pointer);

    // Пока хоть один палец на экране — закрытие не оцениваем
    // (флаг мультитача живёт до последнего up).
    if (_activePointers.isNotEmpty) {
      return;
    }

    final wasMultiTouch = _multiTouch;

    _primaryPointer = null;

    _multiTouch = false;

    final drag = _dragDy;

    final dragX = _dragDx.abs();

    _dragDy = 0;

    _dragDx = 0;

    // Закрытие — только ОДНОпальцевый свайп вниз, явно
    // вертикальный: dy > 110 и dy > |dx| * 1.5. Диагональный
    // свайп (листание/пан) и щипок просмотр не закрывают
    // (P0-4, 7-й проход).
    if (!_currentPageZoomed &&
        !wasMultiTouch &&
        drag > 110 &&
        drag > dragX * 1.5) {
      Navigator.of(context).pop();

      return;
    }

    if (drag != 0) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;

    final dragOffset =
        _currentPageZoomed ? 0.0 : (_dragDy > 0 ? _dragDy : 0.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.scrimDark,
        // Клавиатура на десктопе (A7, 8-й проход): ←/→ листают
        // кадры, Esc закрывает просмотр. Autofocus — роут пушится
        // поверх, фокус сразу на просмотре.
        body: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                () => _goToPage(_current - 1),
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                () => _goToPage(_current + 1),
            const SingleActivator(LogicalKeyboardKey.escape):
                () => Navigator.of(context).pop(),
          },
          child: Focus(
            autofocus: true,
            child: MouseRegion(
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerEnd,
          onPointerCancel: _onPointerEnd,
          child: Stack(
            children: [
              Positioned.fill(
                child: Opacity(
                  opacity: (1 - dragOffset / 320).clamp(0.5, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, dragOffset * 0.4),
                    child: PageView.builder(
                      controller: _controller,
                      // Увеличенный кадр панорамируется, а не
                      // листается: пан фото не конфликтует с
                      // перелистыванием (P0-9).
                      physics: _currentPageZoomed
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      itemCount: _pageCount,
                      onPageChanged: (index) {
                        setState(() {
                          _current = index;

                          // Страница сменилась — текущим стал другой
                          // кадр; его реальный зум активная страница
                          // доложит сама (didUpdateWidget).
                          _currentPageZoomed = false;
                        });
                      },
                      itemBuilder: (context, index) {
                        if (widget.videoPath != null &&
                            index >= widget.imagePaths.length) {
                          return VideoSlide(
                            assetPath:
                                '${locationAssetBase(widget.islandId)}'
                                '/images/${widget.videoPath}',
                            borderRadius: 0,
                            active: index == _current,
                          );
                        }

                        final label = appL10n(context).photoCounter(
                            index + 1,
                            _pageCount,
                          ) +
                          (widget.semanticLabel != null
                              ? ': ${widget.semanticLabel}'
                              : '');

                        return _ZoomablePhoto(
                          assetPath:
                              '${locationAssetBase(widget.islandId)}'
                              '/images/${widget.imagePaths[index]}',
                          semanticLabel: label,
                          active: index == _current,
                          onActiveZoomChanged: _onActiveZoomChanged,
                        );
                      },
                    ),
                  ),
                ),
              ),

              // Счётчик «N / M» — всегда виден (P1-2).
              Positioned(
                top: topInset + 10,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.scrimDark.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      '${_current + 1} / $_pageCount',
                      style: AppText.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppColors.onScrim,
                      ),
                    ),
                  ),
                ),
              ),

              // Стрелки на десктопе — по hover, как в обычной
              // галерее (A7): появляются при наведении, на touch
              // платформах скрыты — достаточно свайпа.
              if (!_touchMode && _pageCount > 1) ...[
                GalleryNavArrow(
                  tooltip: appL10n(context).prevPhoto,
                  icon: LucideIcons.chevronLeft,
                  visible: _hovered,
                  onPressed:
                      _current > 0 ? () => _goToPage(_current - 1) : null,
                ),
                GalleryNavArrow(
                  tooltip: appL10n(context).nextPhoto,
                  icon: LucideIcons.chevronRight,
                  visible: _hovered,
                  onPressed: _current < _pageCount - 1
                      ? () => _goToPage(_current + 1)
                      : null,
                ),
              ],

              Positioned(
                top: topInset + 8,
                right: 12,
                // PointerInterceptor: на web платформенный канвас
                // карты под route всё ещё ловит тапы — кнопка
                // обязана перехватывать их себе.
                child: PointerInterceptor(
                  child: IconButton(
                    tooltip: appL10n(context).closeViewer,
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor:
                          AppColors.scrimDark.withValues(alpha: 0.45),
                      foregroundColor: AppColors.onScrim,
                      minimumSize: const Size(44, 44),
                    ),
                    icon: const Icon(LucideIcons.x, size: 22),
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
          ),
        ),
      ),
    );
  }
}


/// Кадр полноэкранного просмотрщика: СВОЙ TransformationController
/// (P0-9, 6-й проход — раньше один контроллер делили все страницы
/// PageView, и при зуме соседние кадры во время свайпа получали
/// тот же масштаб) и двойной тап — переключение 1× ↔ 2.5×.
class _ZoomablePhoto extends StatefulWidget {
  const _ZoomablePhoto({
    required this.assetPath,
    required this.semanticLabel,
    required this.active,
    required this.onActiveZoomChanged,
  });

  final String assetPath;

  final String semanticLabel;

  /// Активная (текущая) страница галереи.
  final bool active;

  /// Активная страница докладывает свой зум родителю: PageView
  /// переключает физику листания, свайп-вниз не закрывает.
  final ValueChanged<bool> onActiveZoomChanged;

  @override
  State<_ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends State<_ZoomablePhoto> {
  final TransformationController _zoom = TransformationController();

  @override
  void initState() {
    super.initState();

    _zoom.addListener(_reportZoom);
  }

  @override
  void didUpdateWidget(covariant _ZoomablePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Страница стала текущей — родителю нужен её фактический
    // зум (кадр мог остаться увеличенным с прошлого просмотра).
    if (widget.active != oldWidget.active && widget.active) {
      _reportZoom();
    }
  }

  @override
  void dispose() {
    _zoom.dispose();

    super.dispose();
  }

  bool get _zoomed => _zoom.value.getMaxScaleOnAxis() > 1.01;

  void _reportZoom() {
    if (widget.active) {
      widget.onActiveZoomChanged(_zoomed);
    }
  }

  /// Двойной тап — переключение зума 1× ↔ 2.5× (P0-9).
  void _onDoubleTap() {
    _zoom.value = _zoomed
        ? Matrix4.identity()
        : Matrix4.diagonal3Values(2.5, 2.5, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    // Без Hero: раньше кадр обёртывался в Hero с тегом
    // gallery-zoom-<island>-<index>, но в галерее-источнике Hero
    // есть только у первого кадра (тег poi-image-…) — пары не
    // существовало никогда, полёта не было. Открытие/закрытие
    // анимирует FadeTransition роута (P1-4, 7-й проход).
    return Semantics(
      button: true,
      label: _zoomed
          ? appL10n(context).zoomOut
          : appL10n(context).zoomIn,
      child: GestureDetector(
      onDoubleTap: _onDoubleTap,
      child: InteractiveViewer(
        transformationController: _zoom,
        maxScale: 4,
        child: Center(
          child: Image.asset(
            widget.assetPath,
            fit: BoxFit.contain,
            semanticLabel: widget.semanticLabel,
            // Ассета может не быть (пакет в разработке) —
            // чёрный фон с короткой подписью, без необработанных
            // ошибок декодера.
            errorBuilder: (context, error, stack) {
              return Center(
                child: Text(
                  appL10n(context).photoFailed,
                  style: AppText.chip.copyWith(
                    fontWeight: FontWeight.w400,
                    color: AppColors.onScrim.withValues(alpha: 0.7),
                  ),
                ),
              );
            },
          ),
        ),
      ),
      ),
    );
  }
}

