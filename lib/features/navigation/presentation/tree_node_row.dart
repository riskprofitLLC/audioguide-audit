import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../l10n/l10n.dart';
import '../../../../app/theme.dart';
import '../../poi/models/poi.dart';
import '../../poi/utils/poi_title.dart';

/// Цвета плашек иконок уровней дерева: единая точка вместо
/// восьми копий `Color.lerp` по файлу. Считаются ОТ ПАЛИТРЫ
/// (D3): ночная тема получает свои плашки, не бумажные.
Color treeBoxAegean(AppPalette palette) => palette.selectedContainer;

Color treeBoxOlive(AppPalette palette) => palette.selectedContainerStrong;

Color treeBoxAmber(AppPalette palette) => palette.accentContainer;

Color treeBoxStone(AppPalette palette) => palette.neutralContainer;


/// Бейдж-счётчик в шапке узла дерева (сколько локаций / POI).
class CountBadge extends StatelessWidget {

  const CountBadge({
    super.key,
    required this.value,
  });


  final int value;


  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);


    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: palette.sandLight,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: palette.sand, width: 0.7),
      ),
      child: Text(
        '$value',
        style: AppText.label.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: palette.onSurfaceMuted,
        ),
      ),
    );
  }
}



/// Строка достопримечательности (лист дерева).
class PoiRow extends StatelessWidget {

  const PoiRow({
    super.key,
    required this.islandId,
    required this.poi,
    required this.indent,
    required this.nodeKey,
    required this.onTap,
  });


  final String islandId;

  final Poi poi;

  final int indent;

  /// Ключ узла для тестов.
  final String nodeKey;

  final void Function(String locationId, String poiId) onTap;


  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);



    final label = poiNumberedTitleForUi(context, poi);

    return TreeNode(
      keyName: nodeKey,
      indent: indent,
      icon: LucideIcons.mapPin,
      iconBoxColor: treeBoxAmber(palette),
      iconColor: palette.accentDark,
      title: label,
      titleStyle: AppText.body.copyWith(
        fontWeight: FontWeight.w500,
        color: palette.onSurfaceSecondary,
      ),
      titleMaxLines: 2,
      showExpandIcon: false,
      onTap: () => onTap(islandId, poi.id),
    );
  }
}



/// Узел дерева: строка с иконкой, названием, необязательным
/// чекером раскрытия и тапом.
class TreeNode extends StatelessWidget {

  TreeNode({
    this.keyName,
    required this.indent,
    required this.icon,
    required this.iconBoxColor,
    required this.iconColor,
    required this.title,
    this.titleStyle,
    this.titleMaxLines = 1,
    this.expanded = false,
    this.showExpandIcon = true,
    this.active = false,
    this.trailing,
    this.onTap,
    this.onExpand,
    this.onOpen,
    this.openTooltip,
  }) : super(
          key: keyName == null ? null : ValueKey(keyName),
        );


  /// Ключ узла для тестов (`tree-<путь>`).
  final String? keyName;

  /// Уровень вложенности: 0 — регион, 1 — локация, 2 — маршрут,
  /// 3 — достопримечательность.
  final int indent;

  final IconData icon;

  final Color iconBoxColor;

  final Color iconColor;

  final String title;

  final TextStyle? titleStyle;

  /// Длинные названия листьев (POI) переносятся на вторую
  /// строку, а не обрезаются многоточием на 360 px (A11).
  final int titleMaxLines;

  final bool expanded;

  final bool showExpandIcon;

  /// Текущий выбранный узел (подсвечивается заливкой).
  final bool active;

  final Widget? trailing;

  /// Тап по строке узла (например, переход к локации / маршруту).
  final VoidCallback? onTap;

  /// Тап по чекеру раскрытия. Если не задан — чекер повторяет [onTap].
  final VoidCallback? onExpand;

  /// Кнопка перехода к объекту узла (локация, маршрут). Показывается
  /// рядом с чекером; тап по строке при этом сворачивает/разворачивает,
  /// а не уводит из дерева.
  final VoidCallback? onOpen;

  /// Подсказка кнопки перехода (что именно откроется).
  final String? openTooltip;


  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);


    final theme = Theme.of(context);

    // Семантика узла (A6, 8-й проход): строка — КНОПКА с
    // состоянием «развёрнуто/свёрнуто» (у узлов с чекером),
    // чтобы скринридер различал тап по строке (свернуть/развернуть)
    // и отдельную стрелку перехода. Название и бейдж-счётчик
    // вливаются в узел из дочерних текстов без дублирования.
    return Semantics(
      container: true,
      button: onTap != null,
      expanded: showExpandIcon ? expanded : null,
      child: Padding(
      padding: EdgeInsets.only(left: (indent * 20).toDouble()),
      child: Material(
        color: active ? palette.sandLight : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.block),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.block),
          onTap: onTap,
          child: Padding(
            // Вертикальный отступ 7 + контент 30 = 44 по высоте:
            // тап-цель строки дерева (D).
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: iconBoxColor,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                  ),
                  child: Icon(icon, size: 15, color: iconColor),
                ),

                const SizedBox(width: AppSpace.xs),

                Expanded(
                  child: Text(
                    title,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle ?? theme.textTheme.bodyMedium,
                  ),
                ),

                if (trailing != null) ...[

                  const SizedBox(width: AppSpace.xs),

                  trailing!,
                ],

                if (onOpen != null) ...[

                  const SizedBox(width: 4),

                  _OpenButton(
                    key: ValueKey('$keyName/open'),
                    onTap: onOpen!,
                    tooltip: openTooltip,
                  ),
                ],

                if (showExpandIcon) ...[

                  const SizedBox(width: 4),

                  _ExpandIcon(
                    expanded: expanded,
                    onTap: onExpand ?? onTap,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}



/// Чекер раскрытия узла: шеврон вниз/вправо.
class _ExpandIcon extends StatelessWidget {

  const _ExpandIcon({
    required this.expanded,
    this.onTap,
  });


  final bool expanded;

  final VoidCallback? onTap;


  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);


    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.block),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.block),
        onTap: onTap,
        // Тач-цель ≥ 44×44: визуальный размер иконки не растёт.
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Icon(
              expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
              size: 17,
              color: palette.onSurfaceMuted,
            ),
          ),
        ),
      ),
    );
  }
}



/// Кнопка перехода к объекту узла (локация, маршрут). Тап по строке
/// сворачивает/разворачивает узел, а переход — по этой стрелке.
class _OpenButton extends StatelessWidget {

  const _OpenButton({
    super.key,
    required this.onTap,
    this.tooltip,
  });


  final VoidCallback onTap;

  final String? tooltip;


  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);


    // Собственный узел семантики с полным действием «Открыть …»
    // (A6, 8-й проход): стрелка — не безымянный квадратик,
    // а отдельная от строки кнопка перехода.
    final button = Semantics(
      container: true,
      button: true,
      label: tooltip ?? appL10n(context).open,
      child: Material(
        color: palette.surfaceRaised,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // Тач-цель ≥ 44×44: иконка остаётся маленькой.
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Icon(
                LucideIcons.arrowUpRight,
                size: 15,
                color: palette.info,
              ),
            ),
          ),
        ),
      ),
    );

    if (tooltip == null) return button;

    return Tooltip(
      message: tooltip!,
      waitDuration: const Duration(milliseconds: 400),
      child: button,
    );
  }
}




