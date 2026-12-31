import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../overlay_tracker.dart';
import '../theme.dart';
import '../../features/settings/presentation/settings_sheet.dart';



/// Публикуемые шеллом вставки контента.
///
/// AnimatedBuilder в [NavigationShell.build] пересобирает Row
/// при смене видимости мини-плеера, но передаёт тот же
/// identical-инстанс child — поддерево страниц НЕ перестраивалось,
/// и прочитанный один раз отступ застревал (P0-2, 5-й проход).
/// Теперь пересборка создаёт НОВЫЙ [ShellInsets] с актуальным
/// значением: страницы читают отступ через
/// [NavigationShell.contentBottomInset] (зависимость от
/// InheritedWidget) и реально перестраиваются при смене.
class ShellInsets extends InheritedWidget {
  const ShellInsets({
    super.key,
    required this.bottomInset,
    required super.child,
  });

  final double bottomInset;

  @override
  bool updateShouldNotify(ShellInsets oldWidget) =>
      bottomInset != oldWidget.bottomInset;
}

/// Плавающая навигация: капсула-пилюля на телефоне (<600 px),
/// рельс на планшете/десктопе (>=600 px).
///
/// Капсула парит НАД контентом (Scaffold.body — Stack): список
/// и карта продолжаются под ней до нижней кромки экрана,
/// снизу не остаётся полосы фона. Страницы считают нижний
/// отступ через [NavigationShell.contentBottomInset].
class NavigationShell extends ConsumerStatefulWidget {
  const NavigationShell({
    super.key,
    required this.child,
    this.selectedIndex = 0,
    this.branchContextProvider,
  });

  final Widget child;
  final int selectedIndex;

  /// Контекст навигатора ТЕКУЩЕЙ ветки шелла (TASK M).
  ///
  /// Шторки, открытые из страниц шелла, живут в навигаторе ветки
  /// — их модальный барьер не накрывает парящую капсулу. Шторка
  /// настроек из пятого пункта капсулы открывалась с контекстом
  /// самого шелла: маршрут вставал в корневой навигатор и барьер
  /// гас капсулу — она пропадала (жалоба владельца). Провайдер
  /// отдаёт контекст ветки; `null` — фолбэк на контекст шелла.
  final BuildContext? Function()? branchContextProvider;

  /// Высота капсулы (NavigationBar внутри).
  ///
  /// Уменьшена по требованию владельца (было 64): подписи
  /// вкладок остаются читаемыми за счёт размера labelSmall,
  /// воздух вокруг иконки сокращён.
  static const double capsuleHeight = 52;

  /// Отступ капсулы от нижней кромки экрана (жест-бар выше —
  /// через MediaQuery).
  static const double capsuleBottomGap = 10;

  /// Занятый капсулой блок над нижней кромки SafeArea.
  static const double capsuleExtent = capsuleHeight + capsuleBottomGap;

  /// Вертикальный воздух ряда вкладок ОТ КРАЁВ пилюли сверху и
  /// снизу (требование владельца): полшага шкалы [AppSpace] —
  /// между «впритык» и xs(8).
  static const double _kCapsuleRowPadV = AppSpace.xs / 2;

  /// Плашка под значком пункта ряда (обтекает иконку 20 px как
  /// индикатор прежнего NavigationBar): компактная, чтобы ряд с
  /// подписями укладывался в габарит капсулы.
  static const double _kCapsuleIconSlotW =
      40;

  static const double _kCapsuleIconSlotH =
      28;

  /// Высота строки подписи пункта ряда.
  static const double _kCapsuleLabelHeight =
      14;

  /// Нижний отступ контента шелла: парящая капсула + воздух +
  /// системный жест-бар. На десктопе (рельс слева, капсулы нет)
  /// — обычный отступ. Пока мини-плеер виден, добавляется
  /// высота пилюли (+66): конец списка не уходит под неё
  /// (продолжение A2c, 4-й проход).
  ///
  /// Внутри шелла значение приходит из [ShellInsets] — при
  /// смене видимости мини-плеера InheritedWidget пересоздаётся,
  /// и все читатели отступа перестраиваются (P0-2).
  static double contentBottomInset(BuildContext context) {
    final shell =
        context.dependOnInheritedWidgetOfExactType<ShellInsets>();

    if (shell != null) {
      return shell.bottomInset;
    }

    // Вне шелла (страницы деталей на root-навигаторе, тесты):
    // прежний расчёт по MediaQuery и глобальным нотификаторам.
    return _computeBottomInset(context);
  }

  static double _computeBottomInset(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;

    final playerLift =
        miniPlayerVisible.value && modalSheetOpenCount.value == 0
            ? 66.0
            : 0.0;

    if (width >= 600) {
      return 24 + MediaQuery.paddingOf(context).bottom + playerLift;
    }

    return capsuleExtent +
        12 +
        MediaQuery.paddingOf(context).bottom +
        playerLift;
  }

  /// Есть ли под [context] парящая капсула навигации.
  ///
  /// Капсула существует только на телефоне (<600 px) и только
  /// внутри шелла: страницы деталей лежат на root-навигаторе
  /// НАД капсулой, и модальные шторки/SnackBar, открытые из них,
  /// не должны получать отступ «под капсулу» — раньше они
  /// получали лишние ~74 px снизу (P0-2, 7-й проход).
  /// Наличие шелла определяется по [ShellInsets] в дереве.
  static bool hasCapsule(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= 600) {
      return false;
    }

    return context.getInheritedWidgetOfExactType<ShellInsets>() != null;
  }

  /// Нижний отступ контента модальных шторок. Шторки, открытые
  /// из страниц шелла, живут в шелл-навигаторе — ПОД парящей
  /// капсулой, поэтому их нижний контент (плеер, кнопки,
  /// последние строки) обязан заканчиваться выше капсулы.
  /// На десктопе (рельс) и на страницах деталей (root-навигатор
  /// НАД капсулой) капсулы под шторкой нет — обычный отступ
  /// (P0-2, 7-й проход). Системный жест-бар не добавлять:
  /// шторки сами в SafeArea.
  static double sheetBottomInset(BuildContext context) {
    if (hasCapsule(context)) {
      return capsuleExtent + 12;
    }

    return 24;
  }

  @override
  ConsumerState<NavigationShell> createState() => _NavigationShellState();
}

class _NavigationShellState extends ConsumerState<NavigationShell> {

  /// Открыта ли шторка настроек (S2): пункт «Настройки» — не роут,
  /// selectedIndex на него не указывает, поэтому подсветку держит
  /// флаг шторки.
  bool _settingsSheetOpen = false;

  /// Индекс ЕДИНСТВЕННОГО выделенного пункта обеих поверхностей
  /// (TASK T): пока открыта шторка настроек, выбраны только
  /// «Настройки», а роут-пункт гаснет — иначе в ряду горят два
  /// синих пункта сразу (жалоба владельца).
  int _selectedDestinationIndex(List<_NavItem> items) {
    if (_settingsSheetOpen) {
      final sheetIndex = items.indexWhere((item) => item.isSheet);

      if (sheetIndex >= 0) {
        return sheetIndex;
      }
    }

    return widget.selectedIndex;
  }

  @override
  void initState() {
    super.initState();
    settingsSheetOpen.addListener(_onSettingsSheetVisibilityChanged);
  }

  @override
  void dispose() {
    settingsSheetOpen.removeListener(_onSettingsSheetVisibilityChanged);
    super.dispose();
  }

  void _onSettingsSheetVisibilityChanged() {
    if (!mounted) {
      return;
    }

    setState(() {
      _settingsSheetOpen = settingsSheetOpen.value;
    });
  }

  @override
  void didUpdateWidget(NavigationShell oldWidget) {
    super.didUpdateWidget(oldWidget);

    // TASK U: самоизлечение выделения — залипший флаг шторки
    // настроек сбрасывается при смене роута, иначе «Настройки»
    // остаются выделенными вместо пункта, куда пришёл роут.
    if (_settingsSheetOpen &&
        widget.selectedIndex != oldWidget.selectedIndex) {
      settingsSheetOpen.value = false;
    }
  }

  /// Пункты навигации; подписи — из локализации (l10n-фундамент).
  List<_NavItem> _navItems(AppLocalizations l10n) => [
    _NavItem(
      icon: LucideIcons.home,
      activeIcon: LucideIcons.home,
      label: l10n.navHome,
      route: '/home',
    ),
    _NavItem(
      icon: LucideIcons.map,
      activeIcon: LucideIcons.map,
      label: l10n.navMap,
      route: '/map',
    ),
    _NavItem(
      icon: LucideIcons.star,
      // Активная вкладка — ЗАЛИТАЯ звезда: контурная читалась
      // как «не выбрано», выбор виден только по пилюле (A11).
      activeIcon: Icons.star_rounded,
      label: l10n.navFavorites,
      route: '/favorites',
    ),
    _NavItem(
      icon: LucideIcons.search,
      activeIcon: LucideIcons.search,
      label: l10n.navSearch,
      route: '/search',
    ),
    // Пятый пункт пилюли (требование владельца): тот же ряд и
    // та же шторка-пилюля, что четыре вкладки, — но открывает
    // шторку настроек вместо роута.
    _NavItem(
      icon: LucideIcons.settings,
      activeIcon: LucideIcons.settings,
      label: l10n.navSettings,
      route: '',
      isSheet: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 600;

    final items = _navItems(appL10n(context));

    // Клавиатура не сжимает тело шелла (P0-3, 7-й проход):
    // resizeToAvoidBottomInset: false держит карту (platform view)
    // полного размера — она не перерисовывается при вводе в поиске,
    // а капсула не всплывает над клавиатурой: она прячется ниже
    // кромки, пока viewInsets.bottom > 0 (шторка поиска сама
    // добавляет viewInsets к паддингу списка).
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [

          // Контент на всю высоту — под парящей капсулой.
          // Пересборка при смене видимости мини-плеера создаёт
          // НОВЫЙ ShellInsets: страницы-читатели отступа
          // перестраиваются с выросшим/уменьшенным значением
          // (P0-2, 5-й проход).
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge(
                [miniPlayerVisible, modalSheetOpenCount],
              ),
              builder: (context, _) => ShellInsets(
                bottomInset: NavigationShell._computeBottomInset(context),
                child: Row(
                  children: [
                    if (isDesktop) _buildNavigationRail(items),
                    Expanded(child: widget.child),
                  ],
                ),
              ),
            ),
          ),

          // Парящая капсула поверх контента. PointerInterceptor:
          // на web она лежит над платформенным канвасом карты
          // и должна перехватывать тапы себе, а не в холст.
          // При открытой клавиатуре капсула уезжает за нижнюю
          // кромку (Stack клипует) — не висит над клавиатурой
          // поверх результатов поиска (P0-3, 7-й проход).
          if (!isDesktop)
            Positioned(
              left: 14,
              right: 14,
              bottom: NavigationShell.capsuleBottomGap +
                  MediaQuery.paddingOf(context).bottom,
              // C4: Reduce Motion — капсула уходит/возвращается
              // мгновенно, без выезжания.
              child: AnimatedSlide(
                offset: keyboardOpen
                    ? const Offset(0, 3)
                    : Offset.zero,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppMotion.normal,
                curve: AppMotion.curve,
                child: PointerInterceptor(
                  child: _buildCapsule(items),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNavigationRail(List<_NavItem> items) {
    final width = MediaQuery.sizeOf(context).width;

    // Расширенный рельс — от 800 px: подписи справа от иконок.
    final isWide = width >= 800;

    return NavigationRail(
      // TASK T: рельс подчиняется тому же правилу исключительности,
      // что и капсула — выделен один пункт (см. _selectedDestinationIndex).
      selectedIndex: _selectedDestinationIndex(items),
      onDestinationSelected: (i) => _onDestinationSelected(i, items),
      // 600–800 (планшет ZENO 1 — 601 dp): подписи ПОД иконками —
      // четыре иконки без текста («Карта», «Избранное», «Поиск»)
      // были неочевидны (A5, 8-й проход). Extended требует
      // labelType none, поэтому выбор переключается вместе.
      labelType: isWide
          ? NavigationRailLabelType.none
          : NavigationRailLabelType.all,
      extended: isWide,
      // Фон рельса — ролевой (B5).
      backgroundColor: AppPalette.of(context).surfaceRaised,
      destinations: items.map((item) {
        // Tooltip на обеих иконках: у extended подпись и так видна,
        // у all-режима подсказка всплывает при наведении.
        return NavigationRailDestination(
          icon: Tooltip(
            message: item.label,
            child: Icon(item.icon, size: 24),
          ),
          selectedIcon: Tooltip(
            message: item.label,
            child: Icon(item.activeIcon, size: 24),
          ),
          label: Text(item.label),
        );
      }).toList(),
    );
  }

  /// Капсула: NavigationBar в скруглённом контейнере с мягкой
  /// тенью, парит над контентом.
  Widget _buildCapsule(List<_NavItem> items) {
    return DecoratedBox(
      decoration: BoxDecoration(
        // Фон пилюли — ролевой (B1): свой ряд не рисует фон сам
        // (его раньше давал NavigationBar), без него капсула
        // становится прозрачной и текст списков просвечивает.
        color: AppPalette.of(context).surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.capsule),
        // Тень — цветом темы (D1): чёрная тень капсулы на тёмном
        // фоне ночи была кляксой.
        boxShadow:
            AppShadows.floating(AppPalette.of(context).onSurface),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.capsule),
        // NavigationBar внутри себя оборачивает контент в
        // SafeArea и добавляет к своей высоте НЕПОТРЕБЛЁННЫЕ
        // системные паддинги (статус-бар + жест-бар) — на
        // устройствах с крупными вставками капсула раздувалась с
        // 64 до ~185 dp (четверть экрана). Позиционирование
        // капсулы уже учитывает inset в Positioned(bottom:), —
        // внутренние SafeArea-надбавки убираем (4-й проход).
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          removeBottom: true,
          // Вертикальный воздух ряда ОТ КРАЁВ пилюли (требование
          // владельца): значки и подписи не прилипают к скруглениям
          // сверху/снизу. Ряд занимает остаток габарита капсулы.
          //
          // Свой ряд вместо NavigationBar: у Material-версии пять
          // подписей режутся границей ячейки («Избранно»,
          // «Настройк») — здесь подпись масштабируется под ячейку.
          //
          // Жёсткий габарит пилюли: ряд и воздух не растягивают её
          // под контент (ClipRRect тянется под ребенка).
          child: SizedBox(
            height:
                NavigationShell.capsuleHeight,
            child:
                Padding(
              padding:
                  const EdgeInsets.symmetric(
                vertical:
                    NavigationShell._kCapsuleRowPadV,
              ),
              child:
                  Row(
                key:
                    const ValueKey('capsule-row'),
                children:
                    [
                  for (var i = 0;
                      i < items.length;
                      i++)
                    _CapsuleDestination(
                      key:
                          ValueKey(
                              'capsule-destination-${items[i].label}'),
                      item:
                          items[i],
                      // TASK T: выделен РОВНО один пункт ряда — при
                      // открытой шторке настроек только «Настройки».
                      selected: i == _selectedDestinationIndex(items),
                      onTap:
                          () => _onDestinationSelected(i, items),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onDestinationSelected(int index, List<_NavItem> items) {
    // TASK V/R1b: тап по ЛЮБОМУ пункту пилюли гасит открытую
    // модальную поверхность ДО перехода — иначе шторка висит
    // поверх нового экрана (жалоба владельца).
    dismissAllModalSurfaces();

    // «Настройки» — пятый пункт пилюли (требование владельца):
    // тот же ряд и та же шторка-пилюля, что вкладки, но это НЕ
    // роут — открывается та же шторка настроек.
    if (items[index].isSheet) {
      // TASK M: шторка настроек открывается через навигатор
      // ТЕКУЩЕЙ ветки — как шторки страниц шелла. Иначе
      // модальный барьер корневого навигатора накрывает
      // парящую капсулу и она пропадает («Поиск» роут не
      // открывает — поэтому не пропадает).
      final branchContext = widget.branchContextProvider?.call();

      showSettingsSheet(branchContext ?? context);

      return;
    }

    // TASK U: самоизлечение выделения — тап по роут-пункту гасит
    // залипший флаг шторки настроек, иначе выделение осталось бы
    // на «Настройках», хотя роут ушёл на этот пункт.
    if (_settingsSheetOpen) {
      settingsSheetOpen.value = false;
    }

    // Подсветка вкладки следует за роутом (router.dart пересчитывает
    // selectedIndex по location), поэтому локальный стейт не нужен:
    // раньше он задавался только в initState, и подсветка не
    // обновлялась при context.go('/home') с карты.
    if (index == widget.selectedIndex) {
      // Повторный тап по уже активной вкладке «Поиск» заново
      // открывает шторку поиска: адрес /map?search=1 при закрытой
      // шторке (возврат из деталей POI) не пересобирает страницу,
      // и обычный переход ничего бы не сделал (P0-1, 6-й проход).
      if (items[index].route == '/search') {
        searchSheetRequest.value++;
      }

      return;
    }

    context.go(items[index].route);
  }
}

/// Пункт ряда капсулы: значок на плашке выбора + подпись.
///
/// Свой виджет вместо `NavigationDestination`: у Material-ряда
/// пять подписей резались границей ячейки на узких экранах —
/// здесь подпись масштабируется под ячейку ([FittedBox]),
/// а плашка выбора повторяет индикатор прежнего стиля.
class _CapsuleDestination extends StatelessWidget {
  const _CapsuleDestination({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;

  /// Пункт выбран (роут совпадает).
  final bool selected;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    // Выбранный пункт — в языке выбранных чипов (info/onInfo,
    // S2): прежний accent — сигнальный красный, он занят под
    // избранное/выделение на карте и в e2e.
    final color =
        selected ? palette.info : palette.onSurfaceMuted;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: item.label,
        child: InkWell(
          onTap: onTap,
          borderRadius:
              BorderRadius.circular(AppRadius.capsule),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Плашка выбора обтекает значок — как индикатор
              // прежнего NavigationBar.
              Container(
                width:
                      NavigationShell._kCapsuleIconSlotW,
                height:
                      NavigationShell._kCapsuleIconSlotH,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? palette.info.withValues(alpha:
                          0.14)
                      : Colors.transparent,

                  borderRadius:
                      BorderRadius.circular(
                          AppRadius.capsule),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      selected ? item.activeIcon : item.icon,
                      size: 20,
                      color: color,
                    ),
                    // Сигнатура «Маркировки»: красно-белая полоса
                    // тропы под активной вкладкой.
                    if (selected)
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom: 0,
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: palette.accent,
                            borderRadius:
                                BorderRadius.circular(AppRadius.xs),
                            border: Border.all(
                              color: palette.surfaceRaised,
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height:
                  2),

              // Подпись с РУЧНЫМ масштабом под ячейку.
              _CapsuleLabel(
                label:
                    item.label,
                selected:
                    selected,
                color:
                    color,
              ),

            ],

          ),

        ),

      ),

    );

  }
}


/// Подпись пункта ряда капсулы с масштабом под ячейку.
///
/// [FittedBox] не помогает по тонкой причине:`loosen()`
/// сохраняет максимальную ширину — текст сам зажимается под
/// ячейку и режется ДО масштаба. Здесь натуральная ширина
/// меряется [TextPainter] без ограничений и при нехватке места
/// текст масштабируется [Transform] целиком — обрезки нет ни на
/// одной ширине и при любом textScale.
/// Подпись пункта ряда капсулы.
///
/// Рисуется [CustomPaint] через [TextPainter] с масштабом под
/// ячейку штатными средствами лейаута это недетерминированно:
/// [FittedBox] сохраняет максимум ширины в `loosen()` — текст
/// режется ДО масштаба; [OverflowBox] с неограниченной шириной
/// роняет лейаут внутри [Column]. Здесь натуральная ширина
/// меряется без ограничений и текст масштабируется целиком —
/// обрезки нет ни на одной ширине и при любом textScale.
class _CapsuleLabel extends StatelessWidget {
const _CapsuleLabel({
required this.label,
required this.selected,
required this.color,
});

final String label;

final bool selected;

final Color color;

@override

Widget build(BuildContext context)

{

final style =

AppText.label.copyWith(

fontWeight:

selected

? FontWeight.w700 : FontWeight.w500,

color: color,

height:

1,

letterSpacing:

0,

);

return

SizedBox(

height:

NavigationShell._kCapsuleLabelHeight,

width:

double.infinity,

child:

CustomPaint(

painter:

_CapsuleLabelPainter(

label:

label,

style:

style,

textScaler:

MediaQuery.textScalerOf(context),

),

),

);

}
}

/// Художник подписи ряда ...
class _CapsuleLabelPainter extends CustomPainter {
_CapsuleLabelPainter({
required this.label,
required this.style,
required this.textScaler,
});

final String label;

final TextStyle style;

final TextScaler textScaler;

@override

void paint(Canvas canvas, Size size)

{

final painter =

TextPainter(

textDirection:

TextDirection.ltr,

textScaler:

textScaler,

)

..text = TextSpan(text: label, style: style);

painter.layout();

// Масштаб вниз только когда не влезает ...
final scale =

min(1.0,

size.width /

painter.width);

canvas.save();

// Центр по X ...
canvas.translate(size.width / 2, size.height);

canvas.scale(scale);

painter.paint(canvas,

Offset(-painter.width / 2, -painter.height));

canvas.restore();

}

@override

bool shouldRepaint(_CapsuleLabelPainter old)

=> old.label !=

label

||

old.style !=

style

||

old.textScaler !=

textScaler;

}




class _NavItem {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.route,
    this.isSheet = false,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;

  /// Маршрут вкладки; у пункта-шторки ([isSheet]) пустой.
  final String route;

  /// Пункт открывает модальную шторку вместо перехода по роуту.
  final bool isSheet;
}
