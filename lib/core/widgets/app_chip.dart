import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';

/// Единый чип «Атласа» (было четыре разных вёрстки: лента регионов,
/// фильтры поиска, мета-чипы деталей и чипы легенды карты).
///
/// Один язык состояния: выбранный — заливка [AppPalette.info] с
/// текстом [AppPalette.onInfo] (не accentOn: ночью info светлая и
/// белый текст давал ~2:1), невыбранный — плашка [AppPalette.chipSurface]
/// с волосяной рамкой [AppPalette.chipEdge]: шаг контраста к фону
/// страницы, иначе чип выглядит подписью, а не кнопкой.
/// Пилюля, тап-цель 44, семантика button+selected.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    this.icon,
    this.leading,
    this.selected = false,
    this.onTap,
    this.semanticLabel,
    this.check = false,
    this.dense = false,
    this.compact = false,
    this.tall = false,
    this.fillWidth = false,
    this.fill,
    this.textColor,
    this.selectionT,
  });

  /// Подпись чипа.
  final String label;

  /// Ведущий глиф (иконка состояния/категории).
  final IconData? icon;

  /// Произвольный ведущий элемент (образец категории карты).
  final Widget? leading;

  /// Выбранное состояние (заливка акцентом).
  final bool selected;

  /// Обработчик тапа: `null` — чип статичен (мета-подпись).
  final VoidCallback? onTap;

  /// Метка для скринридера.
  final String? semanticLabel;

  /// Галочка успеха («прослушано») вместо ведущего глифа.
  final bool check;

  /// Компактный вариант: мета-подписи деталей (12 px, авто-высота).
  final bool dense;

  /// Уменьшенные горизонтальные отступы пилюли при полной высоте и
  /// тап-цели 44 — для тесных рядов из нескольких чипов (ADD-TURKISH:
  /// переключатель языков контента вырос до трёх).
  final bool compact;


  /// Крупный вариант: ленты переключателей главной (регионы и
  /// локации) — пилюля вырастает до ~34 px, подпись до
  /// [AppText.button]. Тап-цель остаётся 44.
  final bool tall;

  /// Растянуть пилюлю на всю доступную ширину.
  ///
  /// По умолчанию пилюля живёт «по содержимому»: [DecoratedBox]
  /// всегда подстраивается под ребёнка, поэтому даже внутри
  /// `Expanded` заливка остаётся натуральной ширины, а лишнее
  /// место превращается в невидимые отступы — лента выглядит как
  /// кнопки по тексту с пустотами, хотя слоты и растянуты.
  ///
  /// Включают ленты переключателей главной в режиме «чипов мало»:
  /// там кнопки должны занимать всю ширину экрана.
  final bool fillWidth;

  /// Переопределение заливки выбранного состояния.
  final Color? fill;

  /// Переопределение цвета текста выбранного состояния.
  final Color? textColor;

  /// Прогресс выбранного состояния 0..1 для плавной смены цвета
  /// (анимация ленты переключателей): `null` — мгновенное
  /// [selected]. Семантика при этом переключается сразу.
  final double? selectionT;

  bool get _tappable => onTap != null;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    final activeFill = fill ?? palette.info;

    final activeText = textColor ?? palette.onInfo;

    // Плавная смена состояния (selectionT): заливка, текст, иконка и
    // рамка едут от невыбранного к выбранному за то же время, что и
    // перемещение чипа в ленте.
    final t = selectionT ?? (selected ? 1.0 : 0.0);

    final background = Color.lerp(palette.chipSurface, activeFill, t)!;

    final foreground = Color.lerp(palette.onSurface, activeText, t)!;

    // Рамка невыбранного чипа — заметная линия, а не песочный
    // намёк: кнопки лент главной должны читаться как кнопки на
    // фоне страницы (жалоба владельца, 12.11.2026).
    final edgeColor = Color.lerp(palette.chipEdge, activeFill, t)!;

    final leadColor = Color.lerp(
      check ? palette.success : palette.onSurfaceMuted,
      activeText,
      t,
    )!;

    final style = dense
        ? AppText.caption.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            color: leadColor,
          )
        : compact
            ? AppText.caption.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 0.15,
                color: foreground,
              )
            : tall
            ? AppText.button.copyWith(color: foreground)
            : AppText.chip.copyWith(
                color: foreground,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                letterSpacing: 0.15,
              );

    final content = Container(
      padding: EdgeInsets.symmetric(
        // TASK C: у tall-чипа горизонтальные отступы уменьшены
        // (18 →12) — подпись выросла до AppText.button (18 px), и
        // прежние отступы съедали ширину, которую теперь занимает
        // текст: ленты регионов/локаций снова помещаются на телефоне
        // без обрезки подписей.
        horizontal: dense ? 10 : (compact ? 3 : (tall ? 12 : 14)),
        vertical: dense ? 5 : (tall ? 9 : 0),
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: edgeColor,
          width: 1,
        ),
      ),
      child: Row(
        // fillWidth — пилюля занимает всю ширину слота (ленты
        // главной в режиме «чипов мало»); иначе по содержимому.
        mainAxisSize: fillWidth ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 6),
          ],
          if (icon != null || check) ...[
            Icon(
              check ? Icons.check : icon,
              size: dense ? 13 : (tall ? 17 : 15),
              color: leadColor,
            ),
            const SizedBox(width: 6),
          ],
          // Длинная подпись режется эллипсисом, а не переполняет
          // пилюлю при textScale 1.6 на узких экранах.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );

    if (!_tappable) {
      return content;
    }

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          onTap: () {
            HapticFeedback.selectionClick();

            onTap!();
          },
          // Тап-цель 44 при визуальной высоте 36 (dense — авто).
          child: SizedBox(
            height: dense ? null : 44,
            child: Center(child: content),
          ),
        ),
      ),
    );
  }
}
