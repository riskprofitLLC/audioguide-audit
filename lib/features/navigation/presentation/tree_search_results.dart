import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../../l10n/l10n.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/error_state.dart';
import '../../content/models/region_catalog.dart';
import '../../content/services/db_content_service.dart';
import '../../gps/providers/location_providers.dart';
import '../../gps/services/location_service.dart';
import '../../poi/utils/poi_category.dart';
import '../../search/models/search_index_entry.dart';
import '../../search/providers/search_providers.dart';
import '../../search/services/search_db_texts.dart';
import '../../settings/providers/settings_providers.dart';
import '../../trails/utils/format_distance.dart';
import '../models/search_filtering.dart';
import 'tree_node_row.dart';

/// Фильтр результатов поиска (B6.3): Всё / Места / Маршруты /
/// Локации.
enum SearchResultFilter { all, places, trails, locations }

/// Позиция пользователя для результатов поиска (B6.2, 8-й
/// проход; A5, 11-й): последняя известная позиция из
/// [LocationService.lastKnownPosition] — синхронно и БЕЗ
/// запроса датчика. Раньше каждое открытие поиска будило GPS
/// разовым currentPosition() (до 15 с таймаута) ради подписи
/// «~2 км». Нет свежей позиции — дистанции просто не
/// показываются, датчик не трогается.
final _searchUserPositionProvider =
    Provider.autoDispose<({double latitude, double longitude})?>((ref) {
  final position = ref.watch(locationServiceProvider).lastKnownPosition;

  if (position == null) {
    return null;
  }

  return (latitude: position.latitude, longitude: position.longitude);
});

/// Подстрока поиска: регистронезависимое вхождение (кириллица + латиница).
/// Нормализация для поиска (P1-4): регистр, ё→е. Длина строки
/// сохраняется — по свёрнутой копии можно подсветить совпадение
/// в оригинале.
// Нормализация и совпадение — в models/search_filtering.dart (D5);
// здесь forwarding, чтобы остальной файл не переписывать.
String _fold(String value) => foldSearchText(value);

String _normalizeQuery(String query) => normalizeSearchQuery(query);


/// Результаты поиска по названиям локаций, маршрутов и
/// достопримечательностей (и, с пониженным приоритетом, по
/// категориям и описаниям — P1-4). Показываются вместо дерева,
/// когда в поле поиска введён текст.
///
/// A10.2, 8-й проход: данные — ГОТОВЫЙ компактный индекс
/// (tool/build_search_index.py, searchIndexProvider), а не
/// подписка на провайдеры контента всех локаций: на native
/// прежняя схема запускала холодный сидинг всех 9 пакетов при
/// первом запросе. У каждой строки — подпись с путём «регион ·
/// локация». Результаты сгруппированы: Локации / Маршруты /
/// Места, совпадение подсвечено жирным.
class SearchResults extends ConsumerWidget {

  const SearchResults({
    super.key,
    required this.query,
    required this.pending,
    required this.filter,
    required this.onFilterChanged,
    required this.onLocation,
    required this.onTrail,
    required this.onPoi,
  });


  /// ДЕБАУНС-запрос (пустой — пока дебаунс не сработал).
  final String query;

  /// Ввод продолжается — над результатами тонкий индикатор.
  final bool pending;

  /// Фильтр групп (B6.3).
  final SearchResultFilter filter;

  final ValueChanged<SearchResultFilter> onFilterChanged;

  final void Function(String regionId, String locationId) onLocation;

  final void Function(String locationId, String trailId) onTrail;

  final void Function(String locationId, String poiId) onPoi;


  @override
  Widget build(BuildContext context, WidgetRef ref) {


    final normalized = _normalizeQuery(query);

    if (normalized.isEmpty) {
      // Дебаунс ещё держит паузу — рисуем только индикатор.
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }

    // A10.2, 8-й проход: поиск читает ГОТОВЫЙ компактный индекс
    // (tool/build_search_index.py), а не подписывается на
    // poisFamily/trailsFamily всех локаций — на native прежняя
    // схема при первом же запросе запускала холодный сидинг
    // всех 9 пакетов.
    final indexAsync = ref.watch(searchEntriesProvider);

    return indexAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      ),
      error: (_, _) => const SizedBox.shrink(),
      data: (index) => SearchResultsBody(
        index: index,
        normalized: normalized,
        pending: pending,
        query: query,
        filter: filter,
        onFilterChanged: onFilterChanged,
        onLocation: onLocation,
        onTrail: onTrail,
        onPoi: onPoi,
      ),
    );
  }
}


/// «~2,1 км» до точки (B6.2): только когда известны и позиция
/// пользователя, и координаты точки из индекса.
String? _poiDistanceLabel(
  AppLocalizations l10n,
  SearchIndexEntry entry,
  ({double latitude, double longitude})? userPosition,
) {
  final position = userPosition;

  if (position == null || entry.lat == null || entry.lng == null) {
    return null;
  }

  final meters = LocationService.distanceMeters(
    position.latitude,
    position.longitude,
    entry.lat!,
    entry.lng!,
  );

  return '~${formatTrailDistanceL10n(l10n, meters)}';
}


/// Тело результатов по загруженному индексу: группы
/// Локации / Маршруты / Места, совпадение по названию —
/// в начале группы, по описанию/категории — в конце (P1-4).
class SearchResultsBody extends ConsumerWidget {

  const SearchResultsBody({
    super.key,
    required this.index,
    required this.normalized,
    required this.query,
    required this.pending,
    required this.filter,
    required this.onFilterChanged,
    required this.onLocation,
    required this.onTrail,
    required this.onPoi,
  });

  final List<SearchIndexEntry> index;

  final String normalized;

  final String query;

  final bool pending;

  final SearchResultFilter filter;

  final ValueChanged<SearchResultFilter> onFilterChanged;

  final void Function(String regionId, String locationId) onLocation;

  final void Function(String locationId, String trailId) onTrail;

  final void Function(String locationId, String poiId) onPoi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);


    // Позиция пользователя — последняя известная (A5): есть —
    // показываем дистанции, нет — просто без них.
    final userPosition = ref.watch(_searchUserPositionProvider);

    // Тексты точек ещё грузятся из БД — показываем индикатор, чтобы
    // «Ничего не найдено» не мелькало до прихода названий.
    final dbLoading = ref.watch(searchDbContentPartialProvider).loading;

    // N6: матчинг категорий — по локализованному лейблу (в en —
    // английские названия категорий, в ru — как раньше).
    final groups = groupSearchEntries(
      index,
      normalized,
      categoryLabel: (id) => poiCategoryLabelL10n(appL10n(context), id),
    );

    final locationRows = <Widget>[];

    final trailRows = <Widget>[];

    final trailRowsByDescription = <Widget>[];

    Widget trailRow(SearchIndexEntry entry) {
      return _SearchResultRow(
        key: ValueKey('search-trail-${entry.locationId}-${entry.id}'),
        icon: LucideIcons.route,
        iconBoxColor: treeBoxOlive(palette),
        iconColor: palette.secondary,
        // Имя каталога из индекса/пака; у точки название приходит из БД.
        title: entry.displayTitle,
        subtitle: entry.subtitle,
        matchQuery: normalized,
        onTap: () => onTrail(entry.locationId, entry.id),
      );
    }

    for (final entry in groups.locations) {
      locationRows.add(
        _SearchResultRow(
          key: ValueKey('search-location-${entry.id}'),
          icon: LucideIcons.anchor,
          iconBoxColor: treeBoxAegean(palette),
          iconColor: palette.info,
          title: entry.displayTitle,
          subtitle: entry.subtitle,
          matchQuery: normalized,
          onTap: () => onLocation(
            regionOfLocation(entry.id).id,
            entry.id,
          ),
        ),
      );
    }

    for (final entry in groups.trails) {
      trailRows.add(trailRow(entry));
    }

    for (final entry in groups.trailsByDescription) {
      trailRowsByDescription.add(trailRow(entry));
    }

    final poiTitleMatches = groups.poiByTitle;

    final poiMetadataMatches = groups.poiByMetadata;

    // «Рядом» (1a): с позицией внутри каждой подгруппы ближайшие
    // совпадения — сверху; без позиции порядок прежний (по индексу).
    sortEntriesByDistance(
      poiTitleMatches,
      userLat: userPosition?.latitude,
      userLng: userPosition?.longitude,
    );

    sortEntriesByDistance(
      poiMetadataMatches,
      userLat: userPosition?.latitude,
      userLng: userPosition?.longitude,
    );

    Widget poiRow(SearchIndexEntry entry) {
      return _SearchResultRow(
        key: ValueKey('search-poi-${entry.locationId}-${entry.id}'),
        icon: LucideIcons.mapPin,
        iconBoxColor: treeBoxAmber(palette),
        iconColor: palette.accentDark,
        title: entry.displayTitle,
        subtitle: entry.subtitle,
        matchQuery: normalized,
        categoryGlyph: poiCategoryGlyph(entry.category),
        distanceLabel: _poiDistanceLabel(appL10n(context), entry, userPosition),
        onTap: () => onPoi(entry.locationId, entry.id),
      );
    }

    final poiRows = [
      for (final entry in poiTitleMatches) poiRow(entry),
    ];

    final poiRowsByMetadata = [
      for (final entry in poiMetadataMatches) poiRow(entry),
    ];

    final trailGroup = [...trailRows, ...trailRowsByDescription];

    final poiGroup = [...poiRows, ...poiRowsByMetadata];

    // Есть ли совпадения хотя бы в одном виде (БЕЗ фильтра).
    final foundNothing = locationRows.isEmpty &&
        trailGroup.isEmpty &&
        poiGroup.isEmpty;

    if (foundNothing) {
      if (dbLoading) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          ),
        );
      }
      // Единый стиль пустых состояний (B8, 9-й проход).
      return StatePlaceholder(
        icon: LucideIcons.searchX,
        title: appL10n(context).searchNothingFound,
        description: appL10n(context).searchNothingFoundDesc(query.trim()),
        compact: true,
      );
    }

    // Фильтр прячет целые группы, но чипы остаются на экране:
    // из «пустого» фильтра можно выйти одним тапом (A2).
    final showLocations =
        filter == SearchResultFilter.all ||
            filter == SearchResultFilter.locations;

    final showTrails =
        filter == SearchResultFilter.all ||
            filter == SearchResultFilter.trails;

    final showPois =
        filter == SearchResultFilter.all ||
            filter == SearchResultFilter.places;

    final visibleLocations = showLocations ? locationRows : const <Widget>[];

    final visibleTrails = showTrails ? trailGroup : const <Widget>[];

    final visiblePois = showPois ? poiGroup : const <Widget>[];

    final filteredEmpty = visibleLocations.isEmpty &&
        visibleTrails.isEmpty &&
        visiblePois.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [

        // Фильтры результатов (B6.3): Всё / Места / Маршруты /
        // Локации. Показываются всегда, когда по запросу есть
        // совпадения хотя бы в одном виде — фильтр не прячет
        // само наличие (A2, 10-й проход).
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (value, label) in [
                  (SearchResultFilter.all, appL10n(context).allCategories),
                  (SearchResultFilter.places, appL10n(context).searchFilterPlaces),
                  (SearchResultFilter.trails, appL10n(context).searchFilterTrails),
                  (SearchResultFilter.locations, appL10n(context).searchFilterLocations),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: AppChip(
                      key: ValueKey('search-filter-${value.name}'),
                      label: label,
                      selected: filter == value,
                      semanticLabel: appL10n(context).searchFilterSemantics(label),
                      onTap: () => onFilterChanged(value),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Ввод ещё идёт (дебаунс) или грузятся названия точек — тонкая
        // линия над результатами.
        if (pending || dbLoading)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: Colors.transparent,
            ),
          ),

        // В выбранном разделе совпадений нет — компактная
        // заглушка вместо полного «Ничего не найдено» (A2).
        if (filteredEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              appL10n(context).searchNoMatchesInSection,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: palette.onSurfaceMuted,
              ),
            ),
          )
        else ...[
          if (visibleLocations.isNotEmpty) ...[
            _SearchGroupHeader(appL10n(context).searchFilterLocations),
            ...visibleLocations,
          ],

          if (visibleTrails.isNotEmpty) ...[
            _SearchGroupHeader(appL10n(context).searchFilterTrails),
            ...visibleTrails,
          ],

          if (visiblePois.isNotEmpty) ...[
            _SearchGroupHeader(appL10n(context).searchFilterPlaces),
            ...visiblePois,
          ],
        ],
      ],
    );
  }
}


/// Чип фильтра результатов (B6.3): кнопка с состоянием выбора.
///
/// B1 (10-й проход): зона нажатия — 44 по высоте, визуальная
/// пилюля внутри — 36 (Center + ConstrainedBox), иконка/текст
/// не растут.

/// Заголовок группы результатов: Локации / Маршруты / Места.
class _SearchGroupHeader extends StatelessWidget {
  const _SearchGroupHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Text(
        label.toUpperCase(),
        style: AppText.label.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
          color: palette.onSurfaceMuted,
        ),
      ),
    );
  }
}


/// «Недавние» (P1-4): последние открытые точки и маршруты над
/// деревом каталога, пока поле поиска пустое. Скрыт, когда
/// список пуст.
///
/// A10.2, 8-й проход: названия каталога — из поискового индекса, без
/// подписки на контентные провайдеры локаций. TASK SEARCH-INDEX-NO-TEXTS:
/// названия ТОЧЕК живут в БД, поэтому «недавние» тянут контент только
/// своих локаций (`dbContentForIslandsProvider`) — не весь каталог.
class RecentItems extends ConsumerWidget {
  const RecentItems({
    super.key,
    required this.onPoi,
    required this.onTrail,
  });

  final void Function(String locationId, String poiId) onPoi;

  final void Function(String locationId, String trailId) onTrail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);

    final recents = ref.watch(recentItemsProvider);

    if (recents.isEmpty) {
      return const SizedBox.shrink();
    }

    // Имена каталога — из индекса/пака; названия точек — из БД, но только
    // для локаций «недавних» записей.
    final catalog = ref.watch(searchCatalogEntriesProvider).value;

    if (catalog == null) {
      return const SizedBox.shrink();
    }

    final recentKey = dbIslandsKey([
      for (final item in recents)
        if (item.split(':').length == 3) item.split(':')[1],
    ]);

    final dbByIsland =
        ref.watch(dbContentForIslandsProvider(recentKey)).valueOrNull ??
            const <String, DbLocationContent?>{};

    final index = applyDbTextsToSearchEntries(
      catalog,
      (locationId) => dbByIsland[locationId],
    );

    final rows = <Widget>[];

    for (final item in recents) {
      final parts = item.split(':');

      if (parts.length != 3) continue;

      final type = parts[0];

      final locationId = parts[1];

      final id = parts[2];

      final SearchIndexEntry? entry;
      switch (type) {
        case 'poi':
          entry = index
              .where((e) =>
                  e.kind == SearchEntryKind.poi &&
                  e.locationId == locationId &&
                  e.id == id)
              .firstOrNull;
        case 'trail':
          entry = index
              .where((e) =>
                  e.kind == SearchEntryKind.trail &&
                  e.locationId == locationId &&
                  e.id == id)
              .firstOrNull;
        default:
          entry = null;
      }

      if (entry == null) continue;

      rows.add(
        _SearchResultRow(
          key: ValueKey('recent-${entry.kind.name}-$locationId-$id'),
          icon: entry.kind == SearchEntryKind.trail
              ? LucideIcons.route
              : LucideIcons.mapPin,
          iconBoxColor: entry.kind == SearchEntryKind.trail
              ? treeBoxOlive(palette)
              : treeBoxAmber(palette),
          iconColor: entry.kind == SearchEntryKind.trail
              ? palette.info
              : palette.accentDark,
          title: entry.displayTitle,
          subtitle: entry.subtitle,
          onTap: () => entry!.kind == SearchEntryKind.trail
              ? onTrail(locationId, id)
              : onPoi(locationId, id),
        ),
      );
    }

    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SearchGroupHeader(appL10n(context).recentsTitle),
        ...rows,
        const Divider(height: 18),
      ],
    );
  }
}


/// Строка результата поиска: название + подпись с путём к объекту.
/// Совпадение с запросом подсвечено жирным (P1-4).
class _SearchResultRow extends StatelessWidget {

  const _SearchResultRow({
    super.key,
    required this.icon,
    required this.iconBoxColor,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.matchQuery,
    this.categoryGlyph,
    this.distanceLabel,
  });


  final IconData icon;

  /// Глиф категории POI (B6.2): точнее генерической булавки.
  final String? categoryGlyph;

  /// Дистанция до точки («~2,1 км», B6.2), если позиция известна.
  final String? distanceLabel;

  final Color iconBoxColor;

  final Color iconColor;

  final String title;

  final String subtitle;

  final VoidCallback onTap;

  /// Нормализованный запрос — подсветка совпадения в названии
  /// (пустой/`null` — без подсветки).
  final String? matchQuery;


  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);



    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      // Результат поиска — кнопка с полным названием и путём
      // (A6): не безымянный InkWell.
      child: Semantics(
        container: true,
        button: true,
        child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.block),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.block),
          onTap: onTap,
          child: Padding(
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
                  // Иконка результата: у POI — глиф категории
                  // (B6.2), у прочих — переданная иконка.
                  child: categoryGlyph != null
                      ? Image.asset(
                          categoryGlyph!,
                          width: 15,
                          height: 15,
                          color: iconColor,
                          colorBlendMode: BlendMode.srcIn,
                          errorBuilder: (_, _, _) =>
                              Icon(icon, size: 15, color: iconColor),
                        )
                      : Icon(icon, size: 15, color: iconColor),
                ),

                const SizedBox(width: AppSpace.xs),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [

                      Text.rich(
                        _highlightSpans(
                          context,
                          title,
                          matchQuery,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: palette.onSurfaceSecondary,
                        ),
                      ),

                      const SizedBox(height: 2),

                      Text(
                        distanceLabel == null
                            ? subtitle
                            : '$subtitle · $distanceLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(
                          color: palette.onSurfaceMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}


/// Подсветка совпадения в названии (P1-4): сегмент до/после —
/// обычным стилем строки, совпадение — жирным (w900).
TextSpan _highlightSpans(
  BuildContext context,
  String title,
  String? matchQuery,
) {
  final query = matchQuery ?? '';

  if (query.isEmpty) {
    return TextSpan(text: title);
  }

  final folded = _fold(title);

  // ё→е не меняет длину, но на всякий случай свёрнутая копия
  // обязана совпадать по длине — иначе подсветка невозможна.
  if (folded.length != title.length) {
    return TextSpan(text: title);
  }

  final start = folded.indexOf(query);

  if (start < 0) {
    return TextSpan(text: title);
  }

  return TextSpan(
    children: [
      TextSpan(text: title.substring(0, start)),
      TextSpan(
        text: title.substring(start, start + query.length),
        style: const TextStyle(fontWeight: FontWeight.w900),
      ),
      TextSpan(text: title.substring(start + query.length)),
    ],
  );
}

