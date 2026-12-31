import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets.dart';
import '../../../../l10n/l10n.dart';
import '../../../settings/presentation/settings_sheet.dart';

/// Eyebrow-подпись секции: сигнальный ромб + трекинг-строка.
class SectionEyebrow extends StatelessWidget {
  const SectionEyebrow({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {

    return Row(
      children: [
        Transform.rotate(
          angle: 0.785398,
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: AppPalette.of(context).accent,
              borderRadius: BorderRadius.circular(AppRadius.hairline),
            ),
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        // Гибкий текст: трекинг-CAPS на textScale 1.6 не
        // переполняет узкую колонку, а обрезается (P1-5).
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.label.copyWith(
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
              color:
                  AppPalette.of(context).onSurfaceMuted,
            ),
          ),
        ),
      ],
    );
  }
}

/// Баннер «ошибка инициализации» на главном экране.
///
/// Каркас — единый [NoticeBanner] (B2, 11-й проход); здесь —
/// только специфичный футер: сворачиваемая техническая деталь
/// и кнопка повтора. Человеческий текст без технических
/// деталей (принцип ErrorState, P0-5 5-го прохода): сырой
/// '$error' пугал и ничего не объяснял.
class InitErrorNotice extends StatefulWidget {
  const InitErrorNotice({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object error;

  final VoidCallback onRetry;

  @override
  State<InitErrorNotice> createState() => InitErrorNoticeState();
}

class InitErrorNoticeState extends State<InitErrorNotice> {
  bool _detailsVisible = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return NoticeBanner(
      variant: NoticeBannerVariant.error,
      icon: LucideIcons.alertTriangle,
      title: appL10n(context).initErrorTitle,
      message: appL10n(context).initErrorMessage,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Техническая деталь — сворачиваемая строка.
          Semantics(
            button: true,
            expanded: _detailsVisible,
            label: appL10n(context).details,
            child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.card),
            onTap: () => setState(() => _detailsVisible = !_detailsVisible),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _detailsVisible
                        ? LucideIcons.chevronDown
                        : LucideIcons.chevronRight,
                    size: 14,
                    color: theme.colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    appL10n(context).details,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
          if (_detailsVisible)
            Text(
              '${widget.error}',
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.35,
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          const SizedBox(height: 4),
          OutlinedButton(
            onPressed: widget.onRetry,
            child: Text(appL10n(context).retry),
          ),
        ],
      ),
    );
  }
}

/// Заглушка для острова, материал которого ещё в разработке:
/// каркас — единый NoticeBanner (B2, 11-й проход).
class InDevelopmentNotice extends StatelessWidget {
  const InDevelopmentNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);

    return NoticeBanner(
      variant: NoticeBannerVariant.info,
      icon: LucideIcons.construction,
      title: l10n.inDevelopmentTitle,
      message: l10n.inDevelopmentMessage,
    );
  }
}

/// Тихая строка «Настройки» в самом низу списка главной
/// (P0-3, 6-й проход): настройки доступны и без захода в
/// «Избранное», шапку региона не раздуваем.
class SettingsFooterRow extends StatelessWidget {
  const SettingsFooterRow({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpace.m),
        child: TextButton.icon(
          onPressed: () => showSettingsSheet(context),
          icon: const Icon(LucideIcons.settings2, size: 16),
          label: Text(appL10n(context).navSettings),
          style: TextButton.styleFrom(
            foregroundColor: AppPalette.of(context).onSurfaceMuted,
            textStyle: theme.textTheme.labelMedium,
          ),
        ),
      ),
    );
  }
}
