/// Резолв фич карты в объекты данных: составной id («локация/poi-XX»)
/// или исходный id + текущая локация.
///
/// Вынесено из map_state_fields.dart / map_taps.dart: логика не зависит
/// от виджета и контроллера карты.
library;

import '../../poi/models/poi.dart';
import '../../trails/models/trail.dart';
import 'map_feature_ids.dart';

/// POI по составному id фичи (`локация/poi-XX`) либо по исходному id
/// в текущей локации. `null` — не найден.
(Poi, String)? resolvePoiFeature({
  required List<Poi> pois,
  required List<String> poiLocations,
  required String? featureId,
  required bool showAllRegions,
  required String currentLocationId,
}) {
  if (featureId == null || featureId.isEmpty) {
    return null;
  }

  if (!showAllRegions) {
    final index = findPoiIndexById(pois, poiLocations, featureId);

    return index < 0 ? null : (pois[index], poiLocations[index]);
  }

  final parts = splitNamespacedFeatureId(featureId);

  if (parts == null) {
    return null;
  }

  final (locationId, poiId) = parts;

  final index = findPoiIndexById(
    pois,
    poiLocations,
    poiId,
    restrictToLocation: true,
    locationId: locationId,
  );

  return index < 0 ? null : (pois[index], locationId);
}

/// Маршрут по составному id фичи (`локация/trail-XX`) либо по
/// исходному id в текущей локации. `null` — не найден.
(Trail, String)? resolveTrailFeature({
  required List<Trail> trails,
  required List<String> trailLocations,
  required String? featureId,
  required bool showAllRegions,
  required String currentLocationId,
}) {
  if (featureId == null || featureId.isEmpty) {
    return null;
  }

  if (!showAllRegions) {
    final index = findTrailIndexById(trails, trailLocations, featureId);

    return index < 0 ? null : (trails[index], trailLocations[index]);
  }

  final parts = splitNamespacedFeatureId(featureId);

  if (parts == null) {
    return null;
  }

  final (locationId, trailId) = parts;

  final index = findTrailIndexById(
    trails,
    trailLocations,
    trailId,
    restrictToLocation: true,
    locationId: locationId,
  );

  return index < 0 ? null : (trails[index], locationId);
}

/// POI по исходному id в КОНКРЕТНОЙ локации (резолв через properties
/// из queryRenderedFeatures в режиме «все регионы»).
(Poi, String)? findPoiInLocation(
  List<Poi> pois,
  List<String> poiLocations,
  String poiId,
  String locationId,
) {
  final index = findPoiIndexById(
    pois,
    poiLocations,
    poiId,
    restrictToLocation: true,
    locationId: locationId,
  );

  return index < 0 ? null : (pois[index], locationId);
}

/// Маршрут по исходному id в КОНКРЕТНОЙ локации.
(Trail, String)? findTrailInLocation(
  List<Trail> trails,
  List<String> trailLocations,
  String trailId,
  String locationId,
) {
  final index = findTrailIndexById(
    trails,
    trailLocations,
    trailId,
    restrictToLocation: true,
    locationId: locationId,
  );

  return index < 0 ? null : (trails[index], locationId);
}
