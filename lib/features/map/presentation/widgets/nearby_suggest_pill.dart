import 'package:flutter/material.dart';
import '../../../../l10n/l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets/floating_pill.dart';

/// Пилюля «Рядом: … Слушать?» (B5.4, 8-й проход; B6, 9-й —
/// единый визуальный язык с мини-плеером: радиус pill, тень
/// floating, значок слева в круге depth, высота ≥48).
///
/// Живёт на карте: автогид в режиме «Предлагать» не перебивает
/// играющий вручную трек — предлагает послушать соседний
/// рассказ. 10 с — и MapPage тихо убирает пилюлю.
class NearbySuggestPill extends StatelessWidget {
  const NearbySuggestPill({
    super.key,
    required this.title,
    required this.onListen,
    required this.onDismiss,
    this.narrow = false,
  });

  final String title;

  /// Узкий экран (≤420): пилюля во всю ширину, заголовок —
  /// до двух строк (A5, 9-й проход) — раньше при боковом обрезе
  /// right:132 заголовку оставалось ~60 px.
  final bool narrow;

  final VoidCallback onListen;

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    // D2: каркас — единый FloatingPill (радиус pill, тень
    // floating, стекло, значок в круге, тап-цель ≥44).
    final l10n = appL10n(context);

    return PointerInterceptor(
      child: FloatingPill(
        icon: LucideIcons.audioLines,
        tone: FloatingPillTone.info,
        // Тап по самой пилюле — тоже «слушать»: цель больше
        // маленькой кнопки.
        onTap: onListen,
        semanticsLabel: l10n.nearbySemantics(title),
        padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.nearby,
                      style: AppText.eyebrowMuted.copyWith(
                        color: palette.info,
                      ),
                    ),
                    Text(
                      title,
                      maxLines: narrow ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: palette.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            if (narrow)
              // Узкий экран: круглая кнопка-иконка вместо текстовой
              // (A5) — «Слушать?» съедала ~142 px ширины.
              Semantics(
                button: true,
                label: l10n.listenTitle(title),
                child: Tooltip(
                  message: l10n.listenQuestion,
                  excludeFromSemantics: true,
                  child: FilledButton(
                    onPressed: onListen,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      padding: EdgeInsets.zero,
                      shape: const CircleBorder(),
                    ),
                    child: const Icon(LucideIcons.play, size: 18),
                  ),
                ),
              )
            else
              Semantics(
                button: true,
                label: l10n.listenTitle(title),
                child: TextButton(
                  onPressed: onListen,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(44, 44),
                  ),
                  child: Text(l10n.listenQuestion),
                ),
              ),
            Semantics(
              button: true,
              label: l10n.hideSuggestion,
              child: IconButton(
                tooltip: l10n.hide,
                onPressed: onDismiss,
                icon: Icon(
                  LucideIcons.x,
                  size: 16,
                  color: palette.onSurface,
                ),
                style: IconButton.styleFrom(
                  minimumSize: const Size(44, 44),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
