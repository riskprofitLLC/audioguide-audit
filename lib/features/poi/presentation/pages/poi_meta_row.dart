import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../l10n/l10n.dart';
import '../../../../features/settings/providers/listened_providers.dart';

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
class PoiMetaLine extends ConsumerStatefulWidget {
  const PoiMetaLine({
    super.key,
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
  ConsumerState<PoiMetaLine> createState() => PoiMetaLineState();
}

class PoiMetaLineState extends ConsumerState<PoiMetaLine> {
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
        MetaPill(
          label: widget.numberLabel!,
          variant: AppBadgeVariant.info,
          flex: _kNumberFlex,
        ),
      if (widget.categoryLabel != null)
        MetaPill(
          label: widget.categoryLabel!,
          flex: _kCategoryFlex,
        ),
      if (widget.audioLabel != null)
        MetaPill(
          label: listened
              ? '${widget.audioLabel} · ${l10n.listenedSuffix}'
              : widget.audioLabel!,
          icon: listened ? Icons.check : LucideIcons.headphones,
          flex: _kAudioFlex,
        ),
      if (widget.readingLabel != null)
        MetaPill(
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
            MoreButton(
              expanded: _coordsVisible,
              onTap: () => setState(() => _coordsVisible = !_coordsVisible),
            ),
          ],
        ),
        if (_coordsVisible)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: CoordsRow(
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
class MetaPill extends StatelessWidget {
  const MetaPill({
    super.key,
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
class MoreButton extends StatelessWidget {
  const MoreButton({super.key, required this.expanded, required this.onTap});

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
class CoordsRow extends StatelessWidget {
  const CoordsRow({
    super.key,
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
