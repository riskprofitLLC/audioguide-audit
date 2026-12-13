/// Резолв тапа по карте в действие: открыть шторку POI/маршрута,
/// приблизить кластер или ничего не делать.
///
/// Вынесено из map_taps.dart — чистая логика без виджета и
/// контроллера карты.
library;

import '../../poi/models/poi.dart';
import '../../trails/models/trail.dart';
import 'map_feature_resolution.dart';
import 'map_tap_query_layers.dart';

/// Результат резолва тапа по фичам карты.
sealed class TapResolution {
  const TapResolution();
}

/// Открыть шторку точки.
class TapOpenPoi extends TapResolution {
  const TapOpenPoi(this.poi, this.locationId);

  final Poi poi;
  final String locationId;
}

/// Открыть шторку маршрута.
class TapOpenTrail extends TapResolution {
  const TapOpenTrail(this.trail, this.locationId);

  final Trail trail;
  final String locationId;
}

/// В точке только кластер(ы) — приблизить карту.
class TapZoomCluster extends TapResolution {
  const TapZoomCluster();
}

/// Ничего не открываем (фич нет / не резолвятся).
class TapNothing extends TapResolution {
  const TapNothing();
}

/// Резолвит фичи, возвращённые запросом в точке тапа.
///
/// Порядок: не-кластерная фича предпочтительнее кластера; POI ищется
/// по `poiId`/`id` (в режиме «все регионы» — с локацией из `locationId`),
/// затем маршрут по `trailId`/`id`.
TapResolution resolveTapFeatures({
  required List<dynamic> features,
  required bool showAllRegions,
  required List<Poi> pois,
  required List<String> poiLocations,
  required List<Trail> trails,
  required List<String> trailLocations,
}) {
  if (features.isEmpty) {
    return const TapNothing();
  }

  final preferred = preferredTapFeature(features);

  final properties =
      (preferred ?? features.first as Map)['properties'] as Map?;

  // В точке только кластер(ы): приближаем карту, чтобы группа
  // распалась на отдельные точки.
  if (preferred == null && isClusterFeature(properties)) {
    return const TapZoomCluster();
  }

  // В обычном режиме свойства хранят id в поле `id`, в режиме
  // «все регионы» — исходный id в `poiId`/`trailId` и локацию
  // в `locationId`.
  final poiId = properties?['poiId'] ?? properties?['id'];

  if (poiId != null) {
    final locationId = properties?['locationId'] as String? ?? '';

    final found = showAllRegions
        ? findPoiInLocation(pois, poiLocations, poiId.toString(), locationId)
        : resolvePoiFeature(
            pois: pois,
            poiLocations: poiLocations,
            featureId: poiId.toString(),
            showAllRegions: false,
            currentLocationId: '',
          );

    if (found != null) {
      return TapOpenPoi(found.$1, found.$2);
    }
  }

  final trailId = properties?['trailId'] ?? properties?['id'];

  if (trailId != null) {
    final locationId = properties?['locationId'] as String? ?? '';

    final found = showAllRegions
        ? findTrailInLocation(
            trails,
            trailLocations,
            trailId.toString(),
            locationId,
          )
        : resolveTrailFeature(
            trails: trails,
            trailLocations: trailLocations,
            featureId: trailId.toString(),
            showAllRegions: false,
            currentLocationId: '',
          );

    if (found != null) {
      return TapOpenTrail(found.$1, found.$2);
    }
  }

  return const TapNothing();
}
