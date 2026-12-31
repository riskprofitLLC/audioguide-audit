import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme.dart';

/// Высота видимой части hero-галереи.
const double kHeroHeight = 300;

/// Запас высоты gallery-контента для параллакса: внутренний
/// блок выше клипа, поэтому при трансляции не возникает щелей.
const double kHeroOverscroll = 150;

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
    this.height = kHeroHeight,
    this.overscroll = kHeroOverscroll,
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
