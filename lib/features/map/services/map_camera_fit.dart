/// Чистая математика подгонки камеры карты: зум под границы,
/// охват точек, поправки манифеста.
///
/// Вынесено из `map_camera.dart` (часть `map_widget.dart`) по той же
/// причине, что и [locateZoomFor]: расчёт камеры ломался молча —
/// юнит-тест без виджета такой регрессии не видел.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../content/models/manifest.dart';
import '../../poi/models/poi.dart';
import '../../trails/models/trail.dart';

/// Отступ от краёв при подгонке под границы острова
/// (доля размера экрана с каждой стороны).
const double kMapFitPaddingFraction = 0.05;

/// Отступ от краёв при подгонке под маршруты острова.
const double kMapDataPaddingFraction = 0.07;

/// Зум камеры при подсветке точки (?poi=).
const double kMapHighlightPoiZoom = 15.0;

/// Дефолтная камера-фолбэк, когда у локации нет ни `mapBounds`,
/// ни `mapCenter` в манифесте (центр Гемилера).
const CameraPosition kMapFallbackCamera = CameraPosition(
  target: LatLng(36.5536, 29.0703),
  zoom: 12,
);

/// Зум камеры по `mapCenter` манифеста.
const double kMapIslandCameraZoom = 13.0;

/// Зум, когда границы вырождены в точку (dx == dy == 0).
const double kMapDegenerateBoundsZoom = 13.0;

/// Границы допустимого зума после поправки манифеста.
const double kMapMinZoom = 2.0;
const double kMapMaxZoom = 17.0;

double _mercY(double lat) {
  final rad = lat * math.pi / 180;
  return (1 - math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) / 2;
}


/// Zoom, при котором прямоугольник [bounds] целиком помещается
/// в область [size] с отступом [paddingFraction] от краёв.
///
/// Расчёт в веб-меркаторных координатах maplibre: мир на zoom 0 —
/// квадрат 512x512 условных единиц (в отличие от классических
/// 256x256 Google Maps).
double fitZoomForBounds(
  MapBounds bounds,
  Size size, {
  double paddingFraction = kMapFitPaddingFraction,
}) {
  const worldWidth = 512.0;

  final xWest = (bounds.west + 180) / 360;
  final xEast = (bounds.east + 180) / 360;
  final ySouth = _mercY(bounds.south);
  final yNorth = _mercY(bounds.north);

  final dx = (xEast - xWest).abs();
  final dy = (yNorth - ySouth).abs();

  if (dx == 0 && dy == 0) {
    return kMapDegenerateBoundsZoom;
  }

  final availW = size.width * (1 - 2 * paddingFraction);
  final availH = size.height * (1 - 2 * paddingFraction);

  final zoomW = math.log(availW / (dx * worldWidth)) / math.ln2;
  final zoomH = math.log(availH / (dy * worldWidth)) / math.ln2;

  return math.min(zoomW, zoomH).clamp(kMapMinZoom, kMapMaxZoom);
}

/// Прямоугольник, покрывающий все точки маршрутов.
///
/// Если маршрутов нет — прямоугольник по достопримечательностям.
/// Если данных нет вовсе — `null`.
MapBounds? dataBoundsFor(List<Trail> trails, List<Poi> pois) {
  double? west, south, east, north;

  void include(double lat, double lng) {
    if (south == null || lat < south!) {
      south = lat;
    }
    if (north == null || lat > north!) {
      north = lat;
    }
    if (west == null || lng < west!) {
      west = lng;
    }
    if (east == null || lng > east!) {
      east = lng;
    }
  }

  for (final trail in trails) {
    for (final point in trail.points) {
      include(point.latitude, point.longitude);
    }
  }

  if (trails.isEmpty) {
    for (final poi in pois) {
      include(poi.latitude, poi.longitude);
    }
  }

  if (west == null) {
    return null;
  }

  return MapBounds(
    west: west!,
    south: south!,
    east: east!,
    north: north!,
  );
}

/// Объединение двух прямоугольников границ.
///
/// Если [other] равен `null` — возвращает [a] как есть.
MapBounds unionBounds(MapBounds a, MapBounds? other) {
  if (other == null) {
    return a;
  }

  return MapBounds(
    west: math.min(a.west, other.west),
    south: math.min(a.south, other.south),
    east: math.max(a.east, other.east),
    north: math.max(a.north, other.north),
  );
}

/// Поправка зуму из манифеста (`fitZoomAdjustment`) с зажимом
/// в допустимые границы; нулевая поправка не трогает зум.
double applyFitZoomAdjustment(double zoom, Manifest? manifest) {
  final adjust = manifest?.fitZoomAdjustment ?? 0.0;

  if (adjust == 0.0) {
    return zoom;
  }

  return (zoom + adjust).clamp(kMapMinZoom, kMapMaxZoom);
}

/// Накладывает на целевую точку камеры [cam] поправку центра
/// из манифеста (`fitCenterAdjustment`) — сдвиг локации по
/// широте/долготе в градусах.
///
/// Применяется после расчёта подгонки, чтобы масса суши визуально
/// стояла по центру (если она не совпадает с центром
/// маршрутов/границ).
CameraPosition applyFitCenterAdjustment(
  CameraPosition cam,
  Manifest? manifest,
) {
  final adj = manifest?.fitCenterAdjustment;

  if (adj == null) {
    return cam;
  }

  return CameraPosition(
    target: LatLng(
      cam.target.latitude + adj.lat,
      cam.target.longitude + adj.lng,
    ),
    zoom: cam.zoom,
  );
}

/// Начальная камера для локации: из `mapCenter` манифеста,
/// иначе — общий фолбэк.
CameraPosition islandCameraFor(Manifest? manifest) {
  final center = manifest?.mapCenter;

  if (center == null) {
    return kMapFallbackCamera;
  }

  return CameraPosition(
    target: LatLng(center.lat, center.lng),
    zoom: kMapIslandCameraZoom,
  );
}

/// Стартовая камера: подгонка под границы локации из манифеста
/// (`mapBounds`), иначе — центр локации (`mapCenter`), иначе —
/// общий фолбэк.
CameraPosition startCameraFor(Manifest? manifest, Size size) {
  final bounds = manifest?.mapBounds;

  if (bounds != null) {
    return applyFitCenterAdjustment(
      CameraPosition(
        target: LatLng(
          (bounds.south + bounds.north) / 2,
          (bounds.west + bounds.east) / 2,
        ),
        zoom: applyFitZoomAdjustment(
          fitZoomForBounds(bounds, size),
          manifest,
        ),
      ),
      manifest,
    );
  }

  return islandCameraFor(manifest);
}

/// Маршруты для подгонки камеры: выделенный маршрут, если задан
/// и найден, иначе все.
List<Trail> selectFitTrails(List<Trail> trails, String? highlightTrailId) {
  if (highlightTrailId == null || highlightTrailId.isEmpty) {
    return trails;
  }

  final selected = trails.where((t) => t.id == highlightTrailId).toList();

  return selected.isEmpty ? trails : selected;
}

/// Точка интереса для подгонки камеры (zoom 15), если задана и найдена.
Poi? findHighlightPoi(List<Poi> pois, String? highlightPoiId) {
  if (highlightPoiId == null || highlightPoiId.isEmpty) {
    return null;
  }

  for (final poi in pois) {
    if (poi.id == highlightPoiId) {
      return poi;
    }
  }

  return null;
}

/// Камера под данные: выделенный маршрут → его границы; выделенная
/// точка → zoom 15 на ней; иначе объединение границ данных и суши
/// из манифеста (при выделении маршрута объединения нет).
///
/// `null` — данных нет вовсе (камера берётся из манифеста вызывающим).
CameraPosition? computeFitCamera({
  required Manifest? manifest,
  required List<Trail> trails,
  required List<Poi> pois,
  required Size size,
  String? highlightTrailId,
  String? highlightPoiId,
}) {
  final fitTrails = selectFitTrails(trails, highlightTrailId);

  final hasHighlightTrail =
      highlightTrailId != null && highlightTrailId.isNotEmpty;

  if (!hasHighlightTrail) {
    final poi = findHighlightPoi(pois, highlightPoiId);

    if (poi != null) {
      return CameraPosition(
        target: LatLng(poi.latitude, poi.longitude),
        zoom: kMapHighlightPoiZoom,
      );
    }
  }

  final bounds = dataBoundsFor(fitTrails, pois);

  if (bounds == null) {
    return null;
  }

  final fitBounds = hasHighlightTrail
      ? bounds
      : unionBounds(bounds, manifest?.islandBounds);

  final zoom = applyFitZoomAdjustment(
    fitZoomForBounds(
      fitBounds,
      size,
      paddingFraction: kMapDataPaddingFraction,
    ),
    manifest,
  );

  return applyFitCenterAdjustment(
    CameraPosition(
      target: LatLng(
        (fitBounds.south + fitBounds.north) / 2,
        (fitBounds.west + fitBounds.east) / 2,
      ),
      zoom: zoom,
    ),
    manifest,
  );
}

/// Оставляет только элементы [items] текущей локации [locationId]
/// (по параллельному списку [locations]).
List<T> filterByLocation<T>(
  List<T> items,
  List<String> locations,
  String locationId,
) {
  final result = <T>[];

  for (var i = 0; i < items.length; i++) {
    if (locations[i] == locationId) {
      result.add(items[i]);
    }
  }

  return result;
}
