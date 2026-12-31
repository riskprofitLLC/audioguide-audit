import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets/entrance.dart';
import 'home_notices.dart';
import 'location_switcher.dart';
import 'region_switcher.dart';

/// Плавающая шапка главной: ленты регионов и локаций лежат над
/// картой полупрозрачной «шторкой»-пилюлей.
///
/// PointerInterceptor обязателен: на web под шапкой платформенный
/// канвас карты, и без перехватчика тапы уходили бы в карту.
class HomeFloatingHeader extends StatelessWidget {
  const HomeFloatingHeader({
    super.key,
    required this.entrancePlayed,
    required this.eyebrowText,
    this.showEyebrow = true,
  });

  final bool entrancePlayed;
  final String eyebrowText;
  final bool showEyebrow;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return PointerInterceptor(
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpace.s, 10, AppSpace.s, 10),
        decoration: BoxDecoration(
          color: palette.surfaceRaised.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(AppRadius.capsule),
          border: Border.all(
            color: palette.sand.withValues(alpha: 0.9),
          ),
          boxShadow: AppShadows.floating(palette.onSurface),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showEyebrow) ...[
              SectionEyebrow(text: eyebrowText),
              const SizedBox(height: AppSpace.xs),
            ],
            Entrance(
              enabled: !entrancePlayed,
              child: const RegionSwitcher(),
            ),
            const SizedBox(height: AppSpace.xs / 2),
            Entrance(
              enabled: !entrancePlayed,
              delay: const Duration(milliseconds: 120),
              child: const LocationSwitcher(),
            ),
          ],
        ),
      ),
    );
  }
}
