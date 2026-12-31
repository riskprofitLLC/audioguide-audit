import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/l10n.dart';
import 'notice_banner.dart';

/// Предупреждение «Пешие маршруты запрещены» (флаг манифеста
/// локации `hikingForbidden`, сейчас — Кекова).
///
/// Единый виджет для главной и карты: раньше это были две копии с
/// РАЗНЫМ текстом по умолчанию (главная — «Остров является
/// охраняемой исторической зоной…», карта — «Остров — охраняемая
/// историческая зона…»): один и тот же случай читался по-разному.
class HikingForbiddenNotice extends StatelessWidget {
  const HikingForbiddenNotice({
    super.key,
    this.notice,
    this.compact = false,
    this.floating = false,
  });

  /// Текст из манифеста (`trailNotice`); null — локализованный
  /// стандартный текст (`hikingForbiddenBody`).
  final String? notice;

  /// Плотный вариант (карта: баннер не должен закрывать полотно).
  final bool compact;

  /// «Плавающая» тень (баннер лежит поверх карты).
  final bool floating;

  @override
  Widget build(BuildContext context) {
    return NoticeBanner(
      variant: NoticeBannerVariant.warning,
      icon: LucideIcons.ban,
      title: appL10n(context).hikingForbiddenTitle,
      message: notice ?? appL10n(context).hikingForbiddenBody,
      compact: compact,
      floating: floating,
    );
  }
}
