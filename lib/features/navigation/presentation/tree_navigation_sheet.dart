import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/overlay_tracker.dart';
import '../../../app/navigation/navigation_shell.dart';
import '../../../app/theme.dart';
import '../../../core/utils/capitalize.dart';
import '../../../core/utils/logger.dart';
import '../../../core/widgets/app_bottom_sheet.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/skeleton.dart';
import '../../content/models/manifest.dart';
import '../../content/models/region_catalog.dart';
import '../../content/providers/content_providers.dart';
import '../../content/utils/catalog_name_ui.dart';
import '../../map/services/map_input_lock.dart';
import '../../poi/models/poi.dart';
import '../../poi/utils/poi_sort.dart';
import '../../settings/presentation/widgets/language_pack_notice.dart';
import '../../trails/models/trail.dart';
import 'tree_node_row.dart';
import 'tree_search_results.dart';

/// Открывает нижнюю панель «Навигация по проекту» с деревом
/// регионов, локаций, маршрутов и достопримечательностей.
///
/// На время показа шторки жёсты карты блокируются (на web канвас
/// maplibre получает события напрямую из DOM) — паттерн
/// `map_taps.dart`.
Future<void> showTreeNavigationSheet(
  BuildContext context, {
  bool focusSearch = false,
}) async {

  acquireMapInputLock();

  // Мини-плеер прячет пилюлю на время модальной шторки.
  modalSheetOpenCount.value++;

  // TASK V: дерево — единственная модальная поверхность.
  // Чужие поверхности гасятся ДО push и их закрывание ЖДЁТСЯ:
  // push в навигатор с незавершённой анимацией pop отменяет pop,
  // и две шторки остаются в дереве (эталон — showAppBottomSheet).
  final parentId = ActiveModalScope.maybeIdOf(context);

  final pendingClose = closeUnrelatedModalSurfaces(parentId);

  int? surfaceId;

  try {
    if (pendingClose != null) {
      await pendingClose;

      if (!context.mounted) {
        return;
      }
    }

    surfaceId = beginSingleModalSurface(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      sheetAnimationStyle: AppTheme.sheetAnimationStyle,
      builder: (context) => ActiveModalScope(
        surfaceId: surfaceId!,
        child: _TreeNavigationSheet(focusSearch: focusSearch),
      ),
    );
  } finally {
    releaseMapInputLock();

    modalSheetOpenCount.value--;

    final closedSurface = surfaceId;

    if (closedSurface != null) {
      endSingleModalSurface(closedSurface);
    }
  }
}



/// Нижняя панель с деревом каталога проекта.
///
/// Структура берётся из статического каталога [kRegions], названия
/// регионов и локаций — из манифестов, тяжёлый контент локации
/// (маршруты и POI) грузится лениво при раскрытии узла.
///
/// A6 (10-й проход): по умолчанию раскрыты только текущий регион
/// и текущая локация. Раньше панель разворачивала весь каталог —
/// и первое же открытие дерева на native запускало холодный
/// сидинг всех 9 пакетов (bay — 122 КБ). Остальные узлы
/// раскрываются тапом, их контент грузится лениво.
class _TreeNavigationSheet extends ConsumerStatefulWidget {

  const _TreeNavigationSheet({this.focusSearch = false});

  /// Автофокус на строке поиска при открытии
  /// (вкладка «Поиск» в навигации).
  final bool focusSearch;


  @override
  ConsumerState<_TreeNavigationSheet> createState() =>
      _TreeNavigationSheetState();
}


class _TreeNavigationSheetState extends ConsumerState<_TreeNavigationSheet> {

  /// Ключи свёрнутых узлов: строка пути `region[/location[/trail]]` /
  /// `region/location/off` / `region:<id>`.
  ///
  /// По умолчанию свёрнуто ВСЁ: ни регионы, ни локации не раскрыты
  /// (замечание владельца, 11.2026). Раскрытый узел подписывается
  /// на контентные провайдеры своей локации — полностью раскрытое
  /// дерево будило холодный сидинг всех 9 пакетов на native.
  late final Set<String> _collapsed = _defaultCollapsed();

  /// Контроллер поля поиска. Пока в поле введён текст — вместо дерева
  /// показываются плоские результаты поиска.
  final TextEditingController _searchController = TextEditingController();

  /// Дебаунс поиска (P1-4): первый введённый символ больше не
  /// запускает загрузку и сидинг всех локаций — результаты
  /// строятся через 200 мс после того, как ввод замер.
  Timer? _searchDebounce;

  /// Запрос, по которому построены видимые результаты (после
  /// дебаунса).
  String _debouncedQuery = '';

  /// Фильтр групп результатов (B6.3).
  SearchResultFilter _resultFilter = SearchResultFilter.all;


  String get _query => _searchController.text.trim();

  /// Начальное состояние: свёрнуты все регионы и все локации —
  /// дерево открывается полностью закрытым.
  Set<String> _defaultCollapsed() {
    final set = <String>{};

    for (final region in kRegions) {
      set.add('region:${region.id}');

      for (final locationId in region.locationIds) {
        set.add('${region.id}/$locationId');
      }
    }

    return set;
  }


  @override
  void dispose() {

    _searchDebounce?.cancel();

    _searchController.dispose();

    super.dispose();
  }


  /// Ввод в поле поиска: сразу обновляем кнопку очистки,
  /// результаты — с дебаунсом (P1-4).
  void _onSearchChanged() {

    setState(() {});

    _searchDebounce?.cancel();

    final query = _query;

    if (query.isEmpty) {

      if (_debouncedQuery.isNotEmpty) {

        setState(() {

          _debouncedQuery = '';
        });
      }

      return;
    }

    _searchDebounce = Timer(

      const Duration(milliseconds: 200),

      () {

        if (mounted) {

          setState(() {

            _debouncedQuery = _query;

            // Новый запрос — прежний фильтр групп больше не
            // осмыслен (A2, 10-й проход): раньше пустая выдача
            // выбранного фильтра замыкала пользователя без
            // чипов.
            _resultFilter = SearchResultFilter.all;
          });
        }
      },
    );
  }


  void _toggle(String key) {

    setState(() {
      if (_collapsed.contains(key)) {
        _collapsed.remove(key);
      } else {
        _collapsed.add(key);
      }
    });
  }


  /// Переход на главную с выбранной логикой контекста (регион + локация).
  void _goLocation(String regionId, String locationId) {

    AppLogger.info(
      '[TreeNav] location -> $locationId ($regionId)',
    );

    ref.read(currentRegionIdProvider.notifier).state = regionId;
    ref.read(currentIslandIdProvider.notifier).state = locationId;

    // Роутер захватываем ДО pop: после него context деактивирован.
    final router = GoRouter.of(context);
    context.pop();
    router.go('/home');
  }


  void _goTrail(String locationId, String trailId) {

    AppLogger.info(
      '[TreeNav] trail -> $trailId (island=$locationId)',
    );

    _setContext(locationId);

    final router = GoRouter.of(context);
    context.pop();
    router.push('/trail/$trailId?island=$locationId');
  }


  void _goPoi(String locationId, String poiId) {

    AppLogger.info(
      '[TreeNav] poi -> $poiId (island=$locationId)',
    );

    _setContext(locationId);

    final router = GoRouter.of(context);
    context.pop();
    router.push('/poi/$poiId?island=$locationId');
  }


  void _setContext(String locationId) {

    // Локация вне каталога контекст не переключает: regionOfLocation
    // бросает StateError('Bad state: No element') — AU-X5.
    final region = regionOfLocationOrNull(locationId);

    if (region == null) {
      AppLogger.warning(
        '[TreeNav] локация "$locationId" вне каталога, контекст не сменён',
      );

      return;
    }

    ref.read(currentRegionIdProvider.notifier).state = region.id;
    ref.read(currentIslandIdProvider.notifier).state = locationId;
  }


  @override
  Widget build(BuildContext context) {

    final regionsAsync = ref.watch(regionsProvider);

    final locationsAsync = ref.watch(islandsProvider);

    final currentRegionId = ref.watch(currentRegionIdProvider);

    final currentIslandId = ref.watch(currentIslandIdProvider);

    final regionManifests = regionsAsync.value ?? const <Manifest>[];

    final locationManifests = locationsAsync.value ?? const <Manifest>[];

    final query = _query;

    // Пока поле непустое — режим поиска; сами результаты
    // построены по ДЕБАУНС-запросу, старые висят, пока
    // не придут новые (P1-4).
    final showSearch = query.isNotEmpty;

    final searchPending = query != _debouncedQuery;

    return FractionallySizedBox(
      heightFactor: 0.92,
      child: Container(
        decoration: BoxDecoration(
          // Скрим шторки — из темы (B5, 11-й проход).
          color: Theme.of(context).scaffoldBackgroundColor,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [

              // Для перетаскивания шторки — единая ручка каркаса
              // AppBottomSheet (B2, 10-й проход).
              const SheetGrabHandle(),

              _buildHeader(),

              const Divider(height: 1),

              // N6-F3: notice о докачке языкового pack'а — и в шторке
              // дерева/поиска, не только на главной/в настройках.
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: LanguagePackNotice(),
              ),

              Expanded(
                child: SingleChildScrollView(
                  // Низ контента — над парящей капсулой навигации:
                  // без отступа последние строки дерева прячутся
                  // за пилюлю «Главная/Карта/Избранное/Поиск».
                  // Плюс viewInsets: шторка живёт в несжимаемом
                  // теле шелла (resizeToAvoidBottomInset: false) —
                  // клавиатуру лист обязан перекрыть своим
                  // паддингом, иначе результаты поиска уезжают
                  // под неё (P0-3, 7-й проход).
                  padding: EdgeInsets.fromLTRB(
                    10,
                    10,
                    10,
                    NavigationShell.sheetBottomInset(context) +
                        MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: showSearch
                      ? SearchResults(
                          query: _debouncedQuery,
                          pending: searchPending,
                          filter: _resultFilter,
                          onFilterChanged: (filter) => setState(() {
                            _resultFilter = filter;
                          }),
                          onLocation: _goLocation,
                          onTrail: _goTrail,
                          onPoi: _goPoi,
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Пустое состояние поиска (P1-4):
                            // последние открытые объекты над деревом.
                            RecentItems(
                              onPoi: _goPoi,
                              onTrail: _goTrail,
                            ),
                            _buildTree(
                              loading: regionsAsync.isLoading
                                  || locationsAsync.isLoading,
                              hasError: regionsAsync.hasError
                                  || locationsAsync.hasError,
                              regionManifests: regionManifests,
                              locationManifests: locationManifests,
                              currentRegionId: currentRegionId,
                              currentIslandId: currentIslandId,
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }


  /// Дерево каталога (показывается, когда поле поиска пустое).
  Widget _buildTree({
    required bool loading,
    required bool hasError,
    required List<Manifest> regionManifests,
    required List<Manifest> locationManifests,
    required String currentRegionId,
    required String currentIslandId,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [

        if (loading)
          const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SkeletonRow(trailing: true),
              SkeletonRow(trailing: true),
              SkeletonRow(trailing: true),
              SkeletonRow(trailing: true),
            ],
          ),

        if (hasError)
          ErrorState(
            message: appL10n(context).catalogLoadFailed,
            compact: true,
            onRetry: () {
              ref.invalidate(regionsProvider);
              ref.invalidate(islandsProvider);
            },
          ),

        for (var i = 0; i < kRegions.length; i++) ...[

          if (i > 0) const Divider(height: 18),

          _buildRegion(
            region: kRegions[i],
            regionName: catalogNameForUi(
              context,
              _manifestNameOf(regionManifests, kRegions[i].id),
            ),
            locationManifests: locationManifests,
            currentRegionId: currentRegionId,
            currentIslandId: currentIslandId,
          ),
        ],
      ],
    );
  }


  Widget _buildHeader() {


    final palette = AppPalette.of(context);

    final hasQuery = _searchController.text.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 8, 8),
      child: Row(
        children: [

          Expanded(
            child: TextField(
              controller: _searchController,
              autofocus: widget.focusSearch,
              onChanged: (_) => _onSearchChanged(),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: appL10n(context).searchHint,
                hintStyle: AppText.body.copyWith(
                  color: palette.onSurfaceMuted,
                ),
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Icon(
                    LucideIcons.search,
                    size: 18,
                    color: palette.onSurfaceMuted,
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 38,
                  minHeight: 24,
                ),
                suffixIcon: hasQuery
                    ? IconButton(
                        tooltip: appL10n(context).clearSearch,
                        padding: const EdgeInsets.all(6),
                        // Тап-цель 44 (B1, 10-й проход): иконка
                        // остаётся 17 — растёт зона нажатия.
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: Icon(
                          LucideIcons.circleX,
                          size: 17,
                          color: palette.onSurfaceMuted,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                isDense: true,
                filled: true,
                fillColor: palette.surfaceRaised,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  borderSide: BorderSide(
                    color: palette.sand,
                    width: 1,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  borderSide: BorderSide(
                    color: palette.sand,
                    width: 1,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  borderSide: BorderSide(
                    color: palette.info,
                    width: 1.4,
                  ),
                ),
              ),
              style: AppText.body,
            ),
          ),

          const SizedBox(width: AppSpace.xs),

          Material(
            color: palette.surfaceRaised,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: palette.sand, width: 0.9),
              ),
              child: IconButton(
                tooltip: appL10n(context).close,
                iconSize: 18,
                padding: const EdgeInsets.all(AppSpace.s),
                // Тап-цель 44 (B1, 10-й проход).
                constraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                style: IconButton.styleFrom(
                  foregroundColor: palette.onSurface,
                  backgroundColor: palette.surfaceRaised,
                ),
                icon: const Icon(LucideIcons.x),
                onPressed: () => context.pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }


  Widget _buildRegion({
    required Region region,
    required String regionName,
    required List<Manifest> locationManifests,
    required String currentRegionId,
    required String currentIslandId,
  }) {
    final palette = AppPalette.of(context);

    final regionKey = 'region:${region.id}';

    final expanded = !_collapsed.contains(regionKey);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [

        TreeNode(
          keyName: 'tree-region-${region.id}',
          indent: 0,
          icon: LucideIcons.mapPinned,
          iconBoxColor: treeBoxAegean(palette),
          iconColor: palette.info,
          title: regionName,
          titleStyle: _regionStyle(Theme.of(context), palette),
          expanded: expanded,
          onTap: () => _toggle(regionKey),
          onExpand: () => _toggle(regionKey),
          trailing: CountBadge(value: region.locationIds.length),
        ),

        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [

                    for (final locationId in region.locationIds)
                      _buildLocation(
                        region: region,
                        locationId: locationId,
                        locationManifests: locationManifests,
                        currentRegionId: currentRegionId,
                        currentIslandId: currentIslandId,
                      ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }


  Widget _buildLocation({
    required Region region,
    required String locationId,
    required List<Manifest> locationManifests,
    required String currentRegionId,
    required String currentIslandId,
  }) {
    final palette = AppPalette.of(context);

    final locationKey = '${region.id}/$locationId';

    final expanded = !_collapsed.contains(locationKey);

    final manifestName = _manifestNameOf(locationManifests, locationId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [

        TreeNode(
          keyName: 'tree-$locationKey',
          indent: 1,
          icon: LucideIcons.anchor,
          iconBoxColor: treeBoxAegean(palette),
          iconColor: palette.info,
          // Имя локации — из каталога языка контента (БД); без записи
          // честной плашкой, а не русским дублем или сырым id.
          title: capitalize(
            catalogNameForUi(context, manifestName),
          ),
          titleStyle: _locationStyle(Theme.of(context), palette),
          active: region.id == currentRegionId && locationId == currentIslandId,
          expanded: expanded,
          onTap: () => _toggle(locationKey),
          onExpand: () => _toggle(locationKey),
          onOpen: () => _goLocation(region.id, locationId),
          openTooltip: appL10n(context).openLocation(
            capitalize(catalogNameForUi(context, manifestName)),
          ),
        ),

        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: expanded
              ? _LocationContent(
                  islandId: locationId,
                  locationKey: locationKey,
                  collapsed: _collapsed,
                  onToggle: _toggle,
                  onTrail: _goTrail,
                  onPoi: _goPoi,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }


  TextStyle _regionStyle(ThemeData theme, AppPalette palette) =>
      AppText.sectionTitle.copyWith(
        color: palette.onSurface,
      );


  TextStyle _locationStyle(ThemeData theme, AppPalette palette) =>
      AppText.body.copyWith(
        fontWeight: FontWeight.w700,
        color: palette.onSurface,
      );
}



/// Контент локации: маршруты с их POI + группа вне-маршрутных
/// достопримечательностей — всё перечислено сразу, до самого нижнего
/// уровня (сами достопримечательности). Грузится лениво — только
/// когда локация раскрыта.
class _LocationContent extends ConsumerWidget {

  const _LocationContent({
    required this.islandId,
    required this.locationKey,
    required this.collapsed,
    required this.onToggle,
    required this.onTrail,
    required this.onPoi,
  });


  final String islandId;

  final String locationKey;

  /// Ключи свёрнутых узлов панели (маршрут / «вне маршрута»).
  final Set<String> collapsed;

  final void Function(String key) onToggle;

  final void Function(String locationId, String trailId) onTrail;

  final void Function(String locationId, String poiId) onPoi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);


    final theme = Theme.of(context);

    final trailsAsync = ref.watch(trailsFamily(islandId));

    final poisAsync = ref.watch(poisFamily(islandId));

    if (trailsAsync.isLoading || poisAsync.isLoading) {

      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SkeletonRow(trailing: true),
          SkeletonRow(trailing: true),
        ],
      );
    }

    if (trailsAsync.hasError || poisAsync.hasError) {

      return ErrorState(
        message: appL10n(context).locationContentLoadFailed,
        compact: true,
        onRetry: () {
          ref.invalidate(trailsFamily(islandId));
          ref.invalidate(poisFamily(islandId));
        },
      );
    }

    final trails = trailsAsync.value ?? const <Trail>[];

    final pois = poisAsync.value ?? const <Poi>[];

    final children = <Widget>[];

    for (final trail in trails) {

      final trailKey = '$locationKey/${trail.id}';

      final trailExpanded = !collapsed.contains(trailKey);

      final trailPois = sortPoisForDisplay(
        pois.where((p) => p.trailIds.contains(trail.id)),
      );

      children.add(
        TreeNode(
          keyName: 'tree-$trailKey',
          indent: 2,
          icon: LucideIcons.route,
          iconBoxColor: treeBoxOlive(palette),
          // B2: роль палитры вместо светлой shoal.
          iconColor: palette.info,
          title: catalogNameForUi(context, trail.name),
          titleStyle: AppText.body.copyWith(
            fontWeight: FontWeight.w700,
            color: palette.onSurface,
          ),
          expanded: trailExpanded,
          onTap: () => onToggle(trailKey),
          onExpand: () => onToggle(trailKey),
          onOpen: () => onTrail(islandId, trail.id),
          openTooltip: appL10n(context)
              .openTrail(catalogNameForUi(context, trail.name)),
          trailing: CountBadge(value: trailPois.length),
        ),
      );

      children.add(
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: !trailExpanded
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final poi in trailPois)
                      PoiRow(
                        islandId: islandId,
                        poi: poi,
                        indent: 3,
                        nodeKey: 'tree-$trailKey/${poi.id}',
                        onTap: onPoi,
                      ),
                  ],
                ),
        ),
      );
    }

    final offRoute =
        sortPoisForDisplay(pois.where((p) => p.trailIds.isEmpty));

    if (offRoute.isNotEmpty) {

      final offKey = '$locationKey/off';

      final offExpanded = !collapsed.contains(offKey);

      children.add(
        TreeNode(
          keyName: 'tree-$offKey',
          indent: 2,
          icon: LucideIcons.mapPin,
          iconBoxColor: treeBoxStone(palette),
          iconColor: palette.onSurfaceMuted,
          title: appL10n(context).offRouteSection,
          titleStyle: AppText.chip.copyWith(
            letterSpacing: 0.1,
            color: palette.onSurfaceSecondary,
          ),
          expanded: offExpanded,
          onTap: () => onToggle(offKey),
          onExpand: () => onToggle(offKey),
          trailing: CountBadge(value: offRoute.length),
        ),
      );

      children.add(
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: !offExpanded
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final poi in offRoute)
                      PoiRow(
                        islandId: islandId,
                        poi: poi,
                        indent: 3,
                        nodeKey: 'tree-$offKey/${poi.id}',
                        onTap: onPoi,
                      ),
                  ],
                ),
        ),
      );
    }

    if (children.isEmpty) {

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        child: Text(
          appL10n(context).contentNotAdded,
          style: theme.textTheme.bodySmall,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}



/// Имя объекта каталога из манифеста по его id (или null).
String? _manifestNameOf(List<Manifest> manifests, String id) {

  for (final m in manifests) {

    if (m.id == id) {

      return m.name;
    }
  }

  return null;
}


