/// Резолв тапа по карте: какие слои спрашивать у maplibre и как
/// отфильтровать их по фактически существующим слоям стиля.
///
/// TASK MAP-TWO-BUGS: maplibre бросает исключение на ВЕСЬ запрос,
/// если хотя бы один слой из списка отсутствует в стиле. В локации
/// без маршрутов слой `trail-lines` не создаётся, поэтому тап по POI
/// падал с «The layer 'trail-lines' does not exist» и шторка точки
/// не открывалась.
library;

import 'map_overlay_sync.dart' show
    kMapPoiBallsLayerId,
    kMapPoisClusterCountLayerId,
    kMapPoiIconsLayerId,
    kMapPoiLabelsLayerId,
    kMapPoisClustersLayerId,
    kMapTrailCasingLayerId,
    kMapTrailLinesLayerId;

/// Нужен ли hit-test линий маршрутов.
///
/// Признак «есть что проверять» — реально загруженные трейлы, а не
/// флаг режима: в режиме «все регионы» трейлы всех локаций рисует
/// один слой, но в локации без маршрутов загруженный пакет пуст и
/// слоя нет вовсе.
bool shouldHitTestTrails({
  required bool trailsLoaded,
  required bool showAllRegions,
  required bool manifestHitTest,
}) {
  if (!trailsLoaded) {
    return false;
  }

  return showAllRegions || manifestHitTest;
}

/// Слои для запроса фич в точке тапа (порядок = приоритет фичи).
///
/// Кластерные слои есть на любой полной карте, но не в превью.
/// Кластеры идут ПОСЛЕДНИМИ: фича кластера перекрывала фичи POI и
/// маршрута в той же точке (queryRenderedFeatures отдаёт фичи в
/// порядке аргумента), и тап по линии маршрута приближал карту
/// вместо шторки маршрута.
List<String> buildTapQueryLayerIds({
  required bool preview,
  required bool hitTestTrails,
}) {
  return [
    kMapPoiBallsLayerId,
    kMapPoiIconsLayerId,
    kMapPoiLabelsLayerId,
    if (hitTestTrails) ...[kMapTrailLinesLayerId, kMapTrailCasingLayerId],
    if (!preview) ...[kMapPoisClustersLayerId, kMapPoisClusterCountLayerId],
  ];
}

/// Оставляет из запрошенных слоёв только существующие в стиле.
///
/// [styleLayers] == null — прочитать стиль не удалось: фильтрации
/// нет, запрос уходит как есть (ошибку ловит вызывающий).
List<String> filterExistingLayers(
  List<String> requested,
  Set<String>? styleLayers,
) {
  if (styleLayers == null) {
    return requested;
  }

  return [
    for (final id in requested)
      if (styleLayers.contains(id)) id,
  ];
}
/// Радиус области hit-test'а вокруг тапа в пикселях.
///
/// Тап пальцем неточён: запрос НУЛЕВОЙ площади ([x,y],[x,y])
/// пропускал маркер, если палец попал рядом с шариком, и шторка
/// точки не открывалась («не всегда открывается при нажатии на
/// значок»). Небольшой бокс вокруг тапа ловит рядом лежащий
/// маркер, не задевая соседние точки на обычном зуме.
const double kTapHitTestRadiusPx = 12;

/// Геометрия запроса фич в точке тапа: бокс ±[kTapHitTestRadiusPx].
List<List<double>> tapQueryGeometry(
  double x,
  double y, {
  double radius = kTapHitTestRadiusPx,
}) {
  final r = radius < 0 ? 0.0 : radius;

  return [
    [x - r, y - r],
    [x + r, y + r],
  ];
}

/// Признак фичи КЛАСТЕРА в свойствах ответа запроса фич.
bool isClusterFeature(Map<dynamic, dynamic>? properties) {
  return properties?['point_count'] != null;
}

/// Фича для резолва тапа: ПЕРВЫЙ не-кластер среди ответа.
///
/// Кластер перекрывает одиночный маркер в той же точке (его круг
/// рисуется выше и шире), и `features.first` мог отдать кластер:
/// тап по значку точки приближал карту вместо шторки. Кластер
/// остаётся выбором ТОЛЬКО когда других фич в точке нет.
Map<dynamic, dynamic>? preferredTapFeature(List<dynamic> features) {
  for (final feature in features) {
    if (feature is! Map) {
      continue;
    }

    if (!isClusterFeature(feature['properties'] as Map<dynamic, dynamic>?)) {
      return feature;
    }
  }

  return null;
}

/// Куда ведёт тап по слою: точка, маршрут или «не наш слой».
enum TapLayerTarget { poi, trail, other }

/// Классификация слоя, по которому пришёл тап.
///
/// Кабель (casing) рисуется под линией, но maplibre может отдать его
/// верхним в точке тапа — резолвим как линию маршрута.
TapLayerTarget tapTargetForLayer(String layerId) {
  switch (layerId) {
    case kMapPoiBallsLayerId:
    case kMapPoiIconsLayerId:
    case kMapPoiLabelsLayerId:
      return TapLayerTarget.poi;
    case kMapTrailLinesLayerId:
    case kMapTrailCasingLayerId:
      return TapLayerTarget.trail;
    default:
      return TapLayerTarget.other;
  }
}
