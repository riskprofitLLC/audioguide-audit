import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/theme.dart';
import '../../l10n/l10n.dart';
import '../../features/favorites/presentation/widgets/favorite_star.dart';


/// Плавающая шапка страниц деталей (POI/маршрут).
///
/// Пока страница не прокручена — только статус-бар и плавающая
/// пилюля «назад» поверх hero-фото; после прокрутки (~100 px)
/// разворачивается до полной высоты с заголовком и кнопками.
///
/// Порядок действий справа от названия (POI): Погода → Избранное →
/// QR-код → Отправить → Поиск. У маршрута погоды и QR нет —
/// колбэки необязательные, кнопки просто не строятся.
class StickyAppBar extends StatefulWidget {

  const StickyAppBar({
    super.key,
    required this.showTitle,
    required this.title,
    required this.onBack,
    required this.onFavorite,
    required this.onShare,
    required this.onTree,
    required this.isFavorite,
    this.onWeather,
    this.onQr,
  });

  final bool showTitle;

  final String title;

  final VoidCallback onBack;

  final VoidCallback onFavorite;

  final VoidCallback onShare;

  final VoidCallback onTree;

  /// Погода точки: шторка прогноза по координатам POI.
  final VoidCallback? onWeather;

  /// QR-код точки: генератор кода страницы в приложении.
  final VoidCallback? onQr;

  final bool isFavorite;

  @override
  State<StickyAppBar> createState() => _StickyAppBarState();
}

class _StickyAppBarState extends State<StickyAppBar> {
  /// Импульс тапа по звезде: pop+haptic — только по действию
  /// пользователя, не при подгрузке избранного (P0-4).
  final ValueNotifier<int> _starTap = ValueNotifier<int>(0);

  @override
  void dispose() {
    _starTap.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {

    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    final showTitle = widget.showTitle;

    final topPadding = MediaQuery.of(context).padding.top;
    final reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) == true;
    final animDuration = reduceMotion ? Duration.zero : AppMotion.fast;

    return Stack(
      children: [
        AnimatedPositioned(
          duration: animDuration,
          curve: AppMotion.curve,
          top: 0,
          left: 0,
          right: 0,
          height: showTitle ? kToolbarHeight + topPadding : topPadding,
          child: AnimatedOpacity(
            duration: animDuration,
            curve: AppMotion.curve,
            opacity: showTitle ? 1.0 : 0.0,
            child: IgnorePointer(
              ignoring: !showTitle,
              child: Container(
                decoration: BoxDecoration(
                  // Ролевые поверхности (B5).
                  color: palette.surfaceRaised,
                  border: Border(
                    bottom: BorderSide(
                      color: palette.sand.withValues(alpha: 0.9),
                      width: 1,
                    ),
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      _BarAction(
                        icon: const Icon(LucideIcons.chevronLeft),
                        tooltip: appL10n(context).back,
                        onPressed: widget.onBack,
                      ),
                      if (showTitle)
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      // Порядок действий справа от названия (POI):
                      // Погода → Избранное → QR-код → Отправить →
                      // Поиск. У маршрута погоды и QR нет — колбэки
                      // необязательные, кнопки просто не строятся.
                      if (widget.onWeather != null)
                        _BarAction(
                          icon: const Icon(LucideIcons.cloudSun),
                          tooltip: appL10n(context).weatherAtPlace,
                          onPressed: widget.onWeather!,
                        ),
                      _BarAction(
                        icon: FavoriteStar(
                          filled: widget.isFavorite,
                          size: 22,
                          tapSignal: _starTap,
                        ),
                        onPressed: () {
                          _starTap.value++;

                          widget.onFavorite();
                        },
                        tooltip: widget.isFavorite
                            ? appL10n(context).favoriteRemove
                            : appL10n(context).favoriteAdd,
                      ),
                      if (widget.onQr != null)
                        _BarAction(
                          icon: const Icon(LucideIcons.qrCode),
                          tooltip: appL10n(context).qrCodePoi,
                          onPressed: widget.onQr!,
                        ),
                      _BarAction(
                        icon: const Icon(LucideIcons.share2),
                        tooltip: appL10n(context).share,
                        onPressed: widget.onShare,
                      ),
                      _BarAction(
                        icon: const Icon(LucideIcons.listTree),
                        tooltip: appL10n(context).treeNavigation,
                        onPressed: widget.onTree,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // Плавающая пилюля «назад» — видна, пока свёрнута шапка
        // (hero-фото в деталях). Прячется при развёрнутой шапке,
        // чтобы не дублировать её кнопку «назад».
        Positioned(
          top: topPadding + 8,
          left: 12,
          child: AnimatedOpacity(
            duration: animDuration,
            curve: AppMotion.curve,
            opacity: showTitle ? 0.0 : 1.0,
            child: IgnorePointer(
              ignoring: showTitle,
              child: _HeroBackPill(onBack: widget.onBack),
            ),
          ),
        ),
      ],
    );
  }
}

/// Стеклянная пилюля «назад» поверх hero-фото.
class _HeroBackPill extends StatelessWidget {
  const _HeroBackPill({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    // Тап-цель 44×44 (P1-1, 6-й проход): визуальная пилюля —
    // иконка с паддингом, но цель — полный круг без ужимания.
    final palette = AppPalette.of(context);

    return Semantics(
      label: appL10n(context).back,
      button: true,
      child: Tooltip(
        message: appL10n(context).back,
        child: SizedBox(
          width: 44,
          height: 44,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              boxShadow: AppShadows.floating(palette.onSurface),
            ),
            child: Material(
              color: AppPalette.of(context).surfaceRaised.withValues(alpha: 0.94),
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onBack,
                child: Center(
                  child: Icon(
                    LucideIcons.chevronLeft,
                    size: 22,
                    color: palette.onSurface,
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

/// Размер кнопки верхней строки: тап-цель проекта 44 px при любой
/// плотности темы (comfortablePlatformDensity сжимает IconButton).
const double _kBarActionSize = 44;

/// Кнопка верхней строки фиксированного размера: тап-цель 44 px и
/// одинаковая ширина — длинное название не ломает ряд на узких
/// экранах, а плотность темы не съедает высоту.
class _BarAction extends StatelessWidget {
  const _BarAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final Widget icon;

  final String tooltip;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _kBarActionSize,
      height: _kBarActionSize,
      child: IconButton(
        padding: EdgeInsets.zero,
        iconSize: 22,
        icon: icon,
        onPressed: onPressed,
        tooltip: tooltip,
      ),
    );
  }
}
