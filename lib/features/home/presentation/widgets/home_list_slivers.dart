import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets.dart';
import '../../../../core/widgets/entrance.dart';
import '../../../../l10n/l10n.dart';
import '../../../../features/content/providers/content_providers.dart';
import '../../../../features/content/utils/catalog_name_ui.dart';
import '../../../../features/favorites/providers/favorites_providers.dart';
import '../../../../features/poi/models/poi.dart';
import '../../../../features/poi/presentation/widgets/poi_list_tile.dart';
import '../../../../features/trails/utils/trail_gallery.dart';
import '../../../../core/utils/travel_time.dart';
import '../../models/home_model.dart';
import 'island_star_filter.dart';
import 'home_notices.dart';

/// Slivers секций списков (маршруты + вне маршрута) — общий
/// блок для узкой и широкой раскладок (C7 — вынесено из build).
List<Widget> buildHomeListSlivers({
  required BuildContext context,
  required WidgetRef ref,
  required HomeModel model,
  required String islandId,
  required Set<String> favorites,
  required Set<String> listened,
  required bool entrancePlayed,
  required bool islandFilterOn,
  required bool hasTrailSection,
  required bool hikingForbidden,
  required bool trailsHasError,
  required bool trailsIsLoading,
  required bool poisIsLoading,
  required int trailsCount,
  required String? trailNotice,
  required bool isBoat,
  required double boatSpeedKmh,
}) {
    final slivers = <Widget>[];

    final orphanPois = model.orphanPois;

    // Теги Hero-миниатюр — ЧИСТЫЙ расчёт ДО построения slivers
    // (A1, 8-й проход): раньше набор заполнялся побочным эффектом
    // внутри ленивого itemBuilder «Вне маршрута» — после первой
    // прокрутки heroSeen.add возвращал false, и плитка теряла
    // тег: полёт миниатюры в детали молчал. Точка двух маршрутов
    // получает Hero в первой группе, повторные встречи — null;
    // внемаршрутным точкам тег положен всегда (основной контент
    // bay/coast/Памфилии, P2 7-го прохода).
    final heroTags = <String, String?>{};

    void assignHeroTags(List<Poi> pois) {
      for (final poi in pois) {
        heroTags[poi.id] = heroTags.containsKey(poi.id)
            ? null
            : 'poi-image-$islandId-${poi.id}';
      }
    }

    // Группировка POI по маршрутам — из мемоизованной модели
    // (A7, 10-й проход): тап по звезде не пересчитывает её.
    final trailsWithPois = model.trailsWithPois;

    // Видимые точки маршрута — фильтр избранного применяется
    // ПОВЕРХ модели, на последнем шаге (A7).
    List<Poi> visiblePoisOf(List<Poi> trailPois) {
      if (!islandFilterOn) {
        return trailPois;
      }

      return [
        for (final poi in trailPois)
          if (favorites.contains('$islandId/${poi.id}')) poi,
      ];
    }

    for (final trail in trailsWithPois) {
      assignHeroTags(visiblePoisOf(trail.allPois));
    }

    // --- Маршруты ---
    if (hikingForbidden) {
      slivers.add(
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpace.m),
              const AppDivider(),
              const SizedBox(height: AppSpace.s),
              Entrance(
                enabled: !entrancePlayed,
                delay: const Duration(milliseconds: 240),
                child: HikingForbiddenNotice(
                  notice: trailNotice,
                ),
              ),
            ],
          ),
        ),
      );
    } else if (hasTrailSection) {
      slivers.add(
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpace.m),
              const AppDivider(),
              const SizedBox(height: AppSpace.s),
              Entrance(
                enabled: !entrancePlayed,
                delay: const Duration(milliseconds: 240),
                child: SectionTitle(
                  title: appL10n(context).trailsSection,
                  count: trailsCount,
                  action: IslandStarFilter(
                    islandId: islandId,
                    filterOn: islandFilterOn,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.s),
            ],
          ),
        ),
      );

      // Элементы секции: плоские ЗАПИСИ (данные), виджеты по
      // индексу собирает itemBuilder (A4, 8-й проход) — раньше
      // список держал готовые виджеты, и все 46 POI
      // Финике—Анталья строились разом при открытии; ленивым
      // оставался только layout.
      final entries = <HomeEntry>[];

      for (var t = 0; t < trailsWithPois.length; t++) {
        final entry = trailsWithPois[t];

        final visiblePois = visiblePoisOf(entry.allPois);

        if (t > 0) {
          entries.add(const GapEntry(12));
        }

        entries.add(
          TrailEntry(
            trail: entry.trail,
            allPois: entry.allPois,
            visibleCount: visiblePois.length,
            // Каскад ключей — на все точки маршрута, не только
            // видимые при звёзд-фильтре.
            cascadeKeys: [
              for (final poi in entry.allPois) '$islandId/${poi.id}',
            ],
            // Обложка — первый кадр галереи маршрута (общий
            // хелпер с деталями и шторкой, P1-3, 7-й проход):
            // при звёзд-фильтре не меняется, hero-полёт в
            // детали совпадает с первым кадром всегда.
            coverPath: trailCoverAssetPath(
              model.sortedPois,
              entry.trail.id,
              islandId,
            ),
          ),
        );

        if (visiblePois.isNotEmpty) {
          entries.add(const GapEntry(8));

          for (var i = 0; i < visiblePois.length; i++) {
            entries.add(
              PoiTileEntry(
                poi: visiblePois[i],
                heroTag: heroTags[visiblePois[i].id],
                showDivider: i < visiblePois.length - 1,
              ),
            );
          }
        } else {
          entries.add(
            EmptyTrailEntry(
              message: islandFilterOn
                  ? appL10n(context).noFavOnTrailFiltered
                  : appL10n(context).noFavOnTrail,
            ),
          );
        }
      }

      slivers.add(
        // TASK L: ключ по локации — при переключении список
        // заменяется атомарно, элементы не переиспользуются с
        // данными прежней локации (тайлы не «плывут»).
        SliverList.builder(
          key: ValueKey('trail-entries-$islandId'),
          itemCount: entries.length,
          itemBuilder: (context, index) => buildHomeEntry(
            context,
            ref,
            entries[index],
            islandId,
            favorites,
            listened,
            isBoat: isBoat,
            // Скорость на воде — из манифеста локации (баг 16).
            boatSpeedKmh: boatSpeedKmh,
          ),
        ),
      );
    } else if (trailsHasError) {
      slivers.add(
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpace.m),
              const AppDivider(),
              const SizedBox(height: AppSpace.s),
              ErrorState(
                message: appL10n(context).loadTrailsError,
                onRetry: () => ref.invalidate(trailsProvider),
              ),
            ],
          ),
        ),
      );
    } else if (trailsIsLoading) {
      // Скелетон вместо пустоты, пока грузится пакет.
      slivers.add(
        const SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: AppSpace.m),
              AppDivider(),
              SizedBox(height: AppSpace.s),
              SkeletonCard(),
            ],
          ),
        ),
      );
    }

    // --- Загрузка POI ---
    if (poisIsLoading && !trailsIsLoading) {
      slivers.add(
        const SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: AppSpace.m),
              AppDivider(),
              SizedBox(height: AppSpace.s),
              SkeletonRow(trailing: true),
              SkeletonRow(trailing: true),
              SkeletonRow(trailing: true),
              SkeletonRow(trailing: true),
            ],
          ),
        ),
      );
    }

    // --- Пустая локация: ни маршрутов, ни точек ---
    if (!trailsIsLoading &&
        !poisIsLoading &&
        !trailsHasError &&
        trailsWithPois.isEmpty &&
        orphanPois.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.m,
              vertical: AppSpace.xl,
            ),
            child: Column(
              children: [
                Icon(
                  LucideIcons.mapPin,
                  size: 32,
                  color: AppPalette.of(context).onSurfaceMuted,
                ),
                const SizedBox(height: AppSpace.s),
                Text(
                  appL10n(context).locationEmptyTitle,
                  textAlign: TextAlign.center,
                  style: AppText.sectionTitle.copyWith(
                    color: AppPalette.of(context).onSurface,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  appL10n(context).locationEmptyDesc,
                  textAlign: TextAlign.center,
                  style: AppText.body.copyWith(
                    color: AppPalette.of(context).onSurfaceMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // --- Вне маршрута ---
    if (orphanPois.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpace.m),
              const AppDivider(),
              const SizedBox(height: AppSpace.s),
              Entrance(
                enabled: !entrancePlayed,
                delay: const Duration(milliseconds: 300),
                child: SectionTitle(
                  // «Вне маршрута» — точки без привязки к трекам;
                  // прежнее «Локации» путалось с переключателем
                  // локаций выше (B2).
                  title: appL10n(context).offRouteSection,
                  count: orphanPois.length,
                  action: hasTrailSection
                      ? null
                      : IslandStarFilter(
                          islandId: islandId,
                          filterOn: islandFilterOn,
                        ),
                ),
              ),
              const SizedBox(height: AppSpace.s),
            ],
          ),
        ),
      );

      final visibleOrphans = islandFilterOn
          ? [
              for (final poi in orphanPois)
                if (favorites.contains('$islandId/${poi.id}')) poi,
            ]
          : orphanPois;

      // Теги внемаршрутных точек — тем же чистым расчётом.
      assignHeroTags(visibleOrphans);

      if (visibleOrphans.isEmpty) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.m),
              child: Text(
                appL10n(context).noFavorites,
              ),
            ),
          ),
        );
      } else {
        slivers.add(
          SliverList.builder(
            key: ValueKey('orphans-$islandId'),
            itemCount: visibleOrphans.length,
            itemBuilder: (context, index) => buildHomePoiTile(
              context,
              ref,
              visibleOrphans[index],
              islandId,
              favorites,
              heroTag: heroTags[visibleOrphans[index].id],
              showDivider: index < visibleOrphans.length - 1,
            ),
          ),
        );
      }
    }

    // Тихая строка «Настройки» в самом низу списка: вход в
    // настройки и с главной (P0-3, 6-й проход), без
    // раздувания шапки региона.
    slivers.add(
      const SliverToBoxAdapter(child: SettingsFooterRow()),
    );

    return slivers;
  }

/// Строит виджет по записи списка главной (A4, 8-й проход):
/// записи — чистые данные, сборка виджета происходит в
/// itemBuilder лениво, только для вошедших во вьюпорт.
Widget buildHomeEntry(
  BuildContext context,
  WidgetRef ref,
  HomeEntry entry,
  String islandId,
  Set<String> favorites,
  Set<String> listened, {
  bool isBoat = false,
  double boatSpeedKmh = 8.0,
}) {
  switch (entry) {
    case TrailEntry():
      final trail = entry.trail;

      // Время прохождения из длины — только когда длина
      // известна. Морская локация — «на воде» по скорости
      // манифеста, а не пешеходным 4 км/ч (баг 16, замечания
      // Sonnet).
      final distance = trail.distance;

      final walkingTime = distance != null && distance > 0
          ? '≈ ${travelTimeLabelL10n(appL10n(context), distance, isBoat: isBoat, boatSpeedKmh: boatSpeedKmh)} ${isBoat ? appL10n(context).onWater : appL10n(context).onFoot}'
          : null;

      // Прогресс маршрута (B2.3): сколько точек прослушано.
      var trailListened = 0;

      for (final poi in entry.allPois) {
        if (poi.audioPath != null &&
            listened.contains('$islandId/${poi.id}')) {
          trailListened++;
        }
      }

      final listenedLabel = trailListened > 0
          ? appL10n(context).listenedOf(trailListened, entry.allPois.length)
          : null;

      return TrailCard(
        title: catalogNameForUi(context, trail.name),
        distance: trail.distance,
        poiCount: entry.visibleCount,
        walkingTime: walkingTime,
        listenedLabel: listenedLabel,
        isBoat: isBoat,
        imagePath: entry.coverPath,
        isFavorite: favorites.contains('$islandId/${trail.id}'),
        heroTag: 'trail-image-$islandId-${trail.id}',
        onTap: () => context.push('/trail/${trail.id}?island=$islandId'),
        onFavoriteToggle: () => ref
            .read(favoritesControllerProvider.notifier)
            .toggle('$islandId/${trail.id}', cascadeKeys: entry.cascadeKeys),
      );

    case PoiTileEntry():
      return buildHomePoiTile(
        context,
        ref,
        entry.poi,
        islandId,
        favorites,
        heroTag: entry.heroTag,
        showDivider: entry.showDivider,
      );

    case GapEntry():
      return SizedBox(height: entry.height);

    case EmptyTrailEntry():
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Text(
          entry.message,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontStyle: FontStyle.italic,
                color: AppPalette.of(context).onSurfaceMuted,
              ),
        ),
      );
  }
}

/// Строка точки интереса (единый стиль для «Маршрутов» и
/// «Вне маршрута»). Миниатюра — общий [PoiThumbnail] (B9);
/// тег Hero уникален в пределах страницы — дубль POI в другой
/// группе маршрутов его уже не получит (B7). Тег приходит
/// ИЗВНЕ чистым расчётом (A1, 8-й проход) — здесь только чтение.
Widget buildHomePoiTile(
  BuildContext context,
  WidgetRef ref,
  Poi poi,
  String islandId,
  Set<String> favorites, {
  required bool showDivider,
  String? heroTag,
}) {
  final key = '$islandId/${poi.id}';

  // Вёрстка плитки — общий PoiListTile (та же плитка на странице
  // маршрута); набор избранного приходит СНАРУЖИ — главная
  // мемоизирует его и не подписывает каждую плитку на провайдер.
  return PoiListTile(
    poi: poi,
    islandId: islandId,
    showDivider: showDivider,
    heroTag: heroTag,
    isFavorite: favorites.contains(key),
    onFavoriteToggle: () =>
        ref.read(favoritesControllerProvider.notifier).toggle(key),
  );
}
