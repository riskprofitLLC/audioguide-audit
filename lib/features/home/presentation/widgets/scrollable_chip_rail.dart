import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../../../../app/theme.dart';
import '../../../../core/widgets/app_chip.dart';


/// Элемент горизонтальной ленты чипов: id и подпись.
typedef ChipRailItem = ({String id, String label});


/// Промежуточная доля выделения чипа при прерывании анимации.
///
/// Отсутствующий «откуда» (состав items сменился во время анимации)
/// берёт «куда», а при отсутствии обоих — 0: без non-null assertion.
double lerpChipSelection(double? from, double? to, double t) {
  final f = from ?? to ?? 0.0;
  final target = to ?? 0.0;
  return f + (target - f) * t;
}


/// Рассчитанная раскладка ленты (позиции чипов в двух режимах).
class _RailLayout {

  const _RailLayout({
    required this.order,
    required this.positions,
    required this.total,
    required this.scroll,
  });

  /// Видимый порядок: активный чип первый.
  final List<ChipRailItem> order;

  /// Позиция каждого чипа (левый край и ширина).
  final Map<String, Rect> positions;

  /// Полная ширина содержимого (режим скролла).
  final double total;

  /// true — горизонтальный скролл, false — растянутый ряд.
  final bool scroll;
}


/// Горизонтальная лента чипов с автопрокруткой к активному элементу.
///
/// Заменяет сегментированные контролы главного экрана: чипы занимают
/// ширину по тексту, поэтому длинные названия регионов и локаций не
/// обрезаются — лишнее уезжает в горизонтальную прокрутку. Полосы
/// прокрутки нет; свайп работает пальцем и, на web, мышью.
///
/// Требование владельца: АКТИВНЫЙ чип всегда СЛЕВА от всех остальных
/// (в обоих режимах — растянутом Row и горизонтальном скролле);
/// остальные сохраняют исходный порядок.
class ScrollableChipRail extends StatefulWidget {

  const ScrollableChipRail({
    super.key,
    required this.items,
    required this.activeId,
    required this.onSelect,
    this.icon,
    // B1: null — берём роли палитры (info/onInfo). Прежние значения
    // по умолчанию были хардкодом AppColors.depth/accentOn, и в тёмной
    // теме белый текст на светло-голубой заливке давал ~2:1.
    this.activeFill,
    this.activeTextColor,
    this.activeIconColor,
    this.tall = false,
  });


  final List<ChipRailItem> items;


  final String activeId;


  final ValueChanged<String> onSelect;


  /// Иконка слева от подписи — единая для всех чипов ленты.
  final IconData? icon;


  /// Заливка активного чипа; `null` — [AppPalette.info].
  final Color? activeFill;

  /// Текст/иконка активного чипа; `null` — [AppPalette.onInfo].
  final Color? activeTextColor;


  /// Цвет иконки активного чипа (по умолчанию — цвет текста).
  final Color? activeIconColor;


  /// Крупные чипы (ленты регионов/локаций главной): пилюля ~34 px,
  /// подпись [AppText.button] — переключатели читаются как кнопки,
  /// а не как мелкие подписи.
  final bool tall;


  @override
  State<ScrollableChipRail> createState() => _ScrollableChipRailState();
}


class _ScrollableChipRailState extends State<ScrollableChipRail>
    with TickerProviderStateMixin {

  final ScrollController _controller = ScrollController();

  /// Показывать ли затухание слева/справа (есть что доскроллить).
  bool _fadeLeading = false;
  bool _fadeTrailing = true;

  /// Длительность «переезда» активного чипа влево (300–340 мс по ТЗ).
  static const Duration kSwitchDuration = Duration(milliseconds: 320);

  /// Без пружины и отскока — ровный ход туда-обратно.
  static const Curve kSwitchCurve = Curves.easeInOutCubic;

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: kSwitchDuration,
  )..addListener(_onAnimTick);

  /// Последняя рассчитанная раскладка: позиции и доли выбора чипов.
  Map<String, Rect> _fromPos = {};
  Map<String, Rect> _toPos = {};
  Map<String, double> _fromSel = {};
  Map<String, double> _toSel = {};

  double _lastMaxWidth = 0;
  bool _laidOut = false;

  /// Насколько естественная сумма чипов может превышать ленту, чтобы
  /// всё равно растянуться на всю ширину.
  ///
  /// До 45%: при пропорциональном flex каждый чип теряет не больше
  /// ~30% своей ширины — подписи читаются, лента выглядит рядами
  /// кнопок во всю ширину вместо двух чипов в прокрутке.
  ///
  /// TASK C: подписи tall-чипов выросли до [AppText.button] (18 px),
 /// поэтому естественная сумма пары длинных названий («Побережье» +
 /// «Остров Кекова») приблизилась к прежнему порогу — запас поднят
 /// с 1.4 до 1.45, иначе два чипа уходили в горизонтальную прокрутку
 /// (регрессия требования владельца «кнопки занимают всю ширину»).
  static const double kStretchOverflowFactor = 1.45;

  /// Сколько чипов считается «мало» — им разрешено растянуться даже
  /// при легком переполнении ([kStretchOverflowFactor]).

  /// Регионы из ДВУХ локаций («Фетхие и Гёчек» + «Гемилер»,
  /// «Побережье» + «Остров Кекова», «Даламан» + «Мармарис») своими
  /// названиями шире телефона и уходили в горизонтальную прокрутку,
  /// хотя чипов мало и пустого места в ленте нет.

  /// Три и больше («Памфилия», «Киликия», все регионы) при
  /// переполнении всё равно прокручиваются: растяжение дробило бы
  /// их подписи до нечитаемости.
  static const int kStretchMaxItems = 2;

  /// Кеш замеров ширины чипов: ключ — подпись + иконка +
  /// текст-скейл (P1-1: TextPainter больше не гоняется на
  /// каждый build). Ограничен по размеру — вытесняем самые старые.
  final Map<String, double> _widthCache = {};

  static const int _widthCacheMax = 200;

  String _widthCacheKey(String label) {
    final scale = MediaQuery.textScalerOf(context).scale(1);

    return '$label|${widget.icon ?? ''}|$scale';
  }


  @override
  void initState() {

    super.initState();

    _anim.addStatusListener(_onAnimStatus);
    _controller.addListener(_onScrollFade);

    // Первый кадр рисуем без анимации: контроллер сразу в финале
    // (вне build — установка value в build звала бы setState в build).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _anim.value = 1;
      }
    });
  }


  @override
  void didUpdateWidget(covariant ScrollableChipRail oldWidget) {

    super.didUpdateWidget(oldWidget);

    if (oldWidget.activeId != widget.activeId ||
        oldWidget.items.length != widget.items.length) {

      WidgetsBinding.instance.addPostFrameCallback((_) => _startSwitch());
    }
  }


  @override
  void dispose() {

    _anim.removeStatusListener(_onAnimStatus);

    _controller.removeListener(_onScrollFade);

    _anim.dispose();

    _controller.dispose();

    super.dispose();
  }

  /// Обновляет видимость затуханий по краям ленты.
  void _onScrollFade() {

    if (!_controller.hasClients) {
      return;
    }

    final pos = _controller.position;
    final leading = pos.pixels > 0.5;
    final trailing = pos.pixels < pos.maxScrollExtent - 0.5;

    if (leading != _fadeLeading || trailing != _fadeTrailing) {
      setState(() {
        _fadeLeading = leading;
        _fadeTrailing = trailing;
      });
    }
  }


  void _onAnimTick() {

    if (mounted) {

      setState(() {});
    }
  }


  void _onAnimStatus(AnimationStatus status) {

    if (status == AnimationStatus.completed) {

      // Фиксируем финал: дальше чипы стоят на _to без анимации.
      _fromPos = _toPos;

      _fromSel = _toSel;

      if (mounted) {

        setState(() {});
      }
    }
  }


  /// Переключение активного чипа: считаем новую раскладку и едем к
  /// ней от текущих позиций (прерывание анимации продолжает движение
  /// из того места, где чип остановился).
  void _startSwitch() {

    if (!mounted || !_laidOut) {

      return;
    }

    // Анимация ещё идёт — материализуем текущий кадр в «откуда».
    if (_anim.isAnimating) {

      final t = kSwitchCurve.transform(_anim.value);

      _fromPos = {
        for (final id in _toPos.keys)
          id: Rect.lerp(_fromPos[id] ?? _toPos[id], _toPos[id], t)!,
      };

      _fromSel = {
        for (final id in _toSel.keys)
          id: lerpChipSelection(_fromSel[id], _toSel[id], t),
      };

      _anim.stop();
    }

    _toPos = _computeLayout(_lastMaxWidth).positions;

    _toSel = {
      for (final id in _toPos.keys) id: id == widget.activeId ? 1.0 : 0.0,
    };

    if (MediaQuery.disableAnimationsOf(context)) {

      // Reduce Motion: перестановка мгновенная.
      _anim.value = 1;

      _fromPos = _toPos;

      _fromSel = _toSel;

      setState(() {});

      return;
    }

    _anim.forward(from: 0);

    // В скроллящейся ленте активный чип — первый (слева): скролл
    // едет к нулю синхронно с движением чипов, без двойного хода.
    if (_controller.hasClients && _controller.offset > 0) {

      _controller.animateTo(
        0,
        duration: kSwitchDuration,
        curve: kSwitchCurve,
      );
    }
  }


  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {

        final maxWidth = constraints.maxWidth;

        final layout = _computeLayout(maxWidth);

        _lastMaxWidth = maxWidth;

        // Первый показ и смена состава ряда без анимации — чипы стоят
        // сразу на месте, без «полётов» (контроллер из build не трогаем:
        // установка value здесь звала бы setState во время build).
        final wasLaidOut = _laidOut;

        if (!wasLaidOut) {

          _laidOut = true;

          _fromPos = layout.positions;

          _toPos = layout.positions;

          _fromSel = {
            for (final id in layout.positions.keys)
              id: id == widget.activeId ? 1.0 : 0.0,
          };

          _toSel = _fromSel;
        }

        final animating =
            wasLaidOut && (_anim.isAnimating || _anim.value < 1);

        // Анимации нет (смена ширины/textScale, а не activeId) —
        // раскладка применяется сразу, без «полёта».
        if (!animating) {

          _toPos = layout.positions;

          _fromPos = layout.positions;

          _toSel = {
            for (final id in layout.positions.keys)
              id: id == widget.activeId ? 1.0 : 0.0,
          };

          _fromSel = _toSel;
        }

        final t = animating ? kSwitchCurve.transform(_anim.value) : 1.0;

        // Видимый порядок: активный первый (слева), остальные — в
        // исходном порядке. В Stack едущий чип рисуем ПОСЛЕДНИМ
        // (поверх остальных), а порядок чтения скринридером держим
        // видимым через sortKey.
        final order = layout.order;

        final children = <Widget>[
          for (var i = 0; i < order.length; i++) ...[
            if (order[i].id != widget.activeId)
              _chipAt(order[i], i, layout, t),
          ],
          for (var i = 0; i < order.length; i++) ...[
            if (order[i].id == widget.activeId)
              _chipAt(order[i], i, layout, t),
          ],
        ];

        final stack = SizedBox(
          height: 44,
          width: layout.scroll ? layout.total : maxWidth,
          child: Stack(children: children),
        );

        // Много чипов — горизонтальная прокрутка свайпом (мышь на web
        // тоже тянет ленту).
        if (layout.scroll) {
          // Затухания по краям — намёк, что лента прокручивается.
          // Цвет — фон скаффолда (surface), тапы не перехватывают.
          final surface = AppPalette.of(context).surface;
          // Первый кадр: контроллер ещё не привязан — считаем по раскладке.
          final maxExtent = layout.total - maxWidth;
          final showLeading = _controller.hasClients
              ? _fadeLeading
              : false;
          final showTrailing = _controller.hasClients
              ? _fadeTrailing
              : maxExtent > 0.5;

          Widget fade(bool left) => IgnorePointer(
                child: Container(
                  width: 28,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: left ? Alignment.centerLeft : Alignment.centerRight,
                      end: left ? Alignment.centerRight : Alignment.centerLeft,
                      colors: [surface, surface.withValues(alpha: 0)],
                    ),
                  ),
                ),
              );

          return Stack(
            children: [
              ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  scrollbars: false,
                  dragDevices: const {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                    PointerDeviceKind.stylus,
                  },
                ),
                child: SingleChildScrollView(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: stack,
                ),
              ),
              if (showLeading)
                Positioned(left: 0, top: 0, bottom: 0, child: fade(true)),
              if (showTrailing)
                Positioned(right: 0, top: 0, bottom: 0, child: fade(false)),
            ],
          );
        }

        return stack;
      },
    );
  }


  /// Чип на анимированной позиции: от _fromPos к _toPos за время
  /// контроллера; доля выбора — та же t (цвета едут вместе с ходом).
  Widget _chipAt(
    ChipRailItem item,
    int visibleIndex,
    _RailLayout layout,
    double t,
  ) {

    final to = _toPos[item.id] ?? layout.positions[item.id]!;

    final from = _fromPos[item.id] ?? to;

    final left = from.left + (to.left - from.left) * t;

    final width = from.width + (to.width - from.width) * t;

    final toSel = _toSel[item.id] ?? 0;

    final fromSel = _fromSel[item.id] ?? toSel;

    final selT = fromSel + (toSel - fromSel) * t;

    return Positioned(
      left: left,
      top: 0,
      width: width,
      height: 44,
      child: Semantics(
        sortKey: OrdinalSortKey(visibleIndex.toDouble()),
        child: AppChip(
          label: item.label,
          icon: widget.icon,
          tall: widget.tall,
          fillWidth: !layout.scroll,
          selected: item.id == widget.activeId,
          selectionT: selT,
          fill: widget.activeFill,
          textColor: widget.activeTextColor,
          onTap: () => widget.onSelect(item.id),
        ),
      ),
    );
  }


  /// Раскладка ленты: порядок (активный слева), естественные ширины и
  /// итоговые позиции в одном из двух режимов — растянутом на всю
  /// ширину или горизонтальном скролле.
  _RailLayout _computeLayout(double maxWidth) {

    const gap = 7.0;

    // Активный чип — всегда первый (слева); остальные — в
    // исходном порядке (стабильно, без sort).
    final order = [
      for (final item in widget.items)
        if (item.id == widget.activeId) item,
      for (final item in widget.items)
        if (item.id != widget.activeId) item,
    ];

    final widths = {
      for (final item in order) item.id: _labelWidth(item),
    };

    final naturalSum = widths.values.fold(0.0, (sum, w) => sum + w);

    final natural = naturalSum + gap * (order.length - 1);

    // Мало чипов — растягиваем на всю ширину (свайп не нужен).
    // Три и больше чипов при переполнении не трогаем: их растяжение
    // дробило бы подписи («Памфилия», «Киликия»).
    final fewChips = order.length <= kStretchMaxItems;

    final scroll =
        natural > maxWidth && !(fewChips && natural <= maxWidth * kStretchOverflowFactor);

    final positions = <String, Rect>{};

    var x = 0.0;

    for (final item in order) {

      final w = scroll
          ? widths[item.id]!
          // Растянутый режим: как Expanded с flex = естественная
          // ширина — свободное место делится пропорционально.
          : (maxWidth - gap * (order.length - 1)) * widths[item.id]! / naturalSum;

      positions[item.id] = Rect.fromLTWH(x, 0, w, 44);

      x += w + gap;
    }

    return _RailLayout(
      order: order,
      positions: positions,
      total: x - gap,
      scroll: scroll,
    );
  }


  /// Естественная ширина чипа: подпись + иконка + отступы.
  /// Замер повторяет фактические параметры [AppChip] (шрифт,
  /// отступы, размер иконки) — иначе порог «помещается/скролл» и
  /// flex распределения считаются по не той ширине.
  double _labelWidth(ChipRailItem item) {

    final cacheKey = _widthCacheKey(item.label);

    final cached = _widthCache[cacheKey];

    if (cached != null) {
      return cached;
    }

    final style = widget.tall
        ? AppText.button.copyWith(letterSpacing: 0.2)
        : AppText.chip.copyWith(
            letterSpacing: 0.15,
          );

    final painter = TextPainter(
      text: TextSpan(text: item.label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();

    final iconWidth =
        widget.icon != null ? (widget.tall ? 17.0 + 6.0 : 15.0 + 6.0) : 0.0;

    // Горизонтальные отступы пилюли ×2 + волосяная рамка ×2.
    // TASK C: tall-отступы уменьшены до 12 (было 18) — замер обязан
    // повторять фактические параметры AppChip, иначе порог
    // «помещается/скролл» считает не ту ширину.
    final chrome = widget.tall ? 28.0 : 26.0;

    final width = painter.width + chrome + iconWidth;

    // TextPainter держит нативные ресурсы — освобождаем сразу
    // после замера, иначе на каждом build копятся утечки.
    painter.dispose();

    if (_widthCache.length >= _widthCacheMax) {
      _widthCache.remove(_widthCache.keys.first);
    }
    _widthCache[cacheKey] = width;

    return width;
  }
}
