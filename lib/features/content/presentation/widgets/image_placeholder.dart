import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../l10n/l10n.dart';
import '../../../../app/theme.dart';

/// Заглушка для отсутствующего/не загрузившегося фото точки.
///
/// Показывается вместо изображения, когда у POI нет фото
/// или ассет не найден (например, реальные исторические
/// снимки ещё не добавлены в офлайн-пакет).
///
/// [hero] — «бумажный» вариант для полноэкранного заголовка
/// деталей: градиент бумага→песок, крупный глиф категории и
/// подпись — не серая «заглушка» (A6).
class ImagePlaceholder extends StatelessWidget {

  const ImagePlaceholder({
    super.key,
    this.height,
    this.borderRadius = 12,
    this.message,
    this.hero = false,
    this.glyph,
    this.glyphColor,
  });


  final double? height;

  final double borderRadius;

  final String? message;

  /// Полноэкранный hero-вариант (детали POI/маршрута).
  final bool hero;

  /// Глиф категории (assets/map_icons_flat) — для hero-варианта.
  final String? glyph;

  final Color? glyphColor;


  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    final effectiveMessage = message ?? appL10n(context).photoUnavailable;

    final effectiveGlyphColor = glyphColor ?? palette.onSurfaceSecondary;

    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        // Градиент бумага→песок: тёплый лист, а не серый блок.
        gradient: hero
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  palette.surface,
                  palette.sandLight,
                  palette.sand.withValues(alpha: 0.55),
                ],
                stops: const [0, 0.55, 1],
              )
            : null,
        color: hero ? null : palette.sandLight,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: palette.sand, width: 1),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (glyph != null)
            // Крупный глиф категории — тот же знак, что и
            // маркер на карте (плоская копия SDF-иконки).
            Container(
              padding: EdgeInsets.all(hero ? 9 : 6),
              decoration: BoxDecoration(
                color: palette.surfaceRaised.withValues(alpha: 0.85),
                shape: BoxShape.circle,
                border: Border.all(
                  color: palette.sand.withValues(alpha: 0.9),
                  width: 1,
                ),
              ),
              child: Image.asset(
                glyph!,
                width: hero ? 30 : 18,
                height: hero ? 30 : 18,
                color: effectiveGlyphColor,
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (context, error, stack) => Icon(
                  LucideIcons.camera,
                  size: hero ? 36 : 28,
                  color: AppPalette.of(context).onSurfaceMuted,
                ),
              ),
            )
          else
            Icon(
              LucideIcons.camera,
              size: hero ? 36 : 32,
              color: AppPalette.of(context).onSurfaceMuted,
            ),
          const SizedBox(height: AppSpace.xs),
          Text(
            effectiveMessage,
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(
              letterSpacing: hero ? 0.3 : 0.6,
              color: palette.onSurfaceSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

