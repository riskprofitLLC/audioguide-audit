/// Чистые хелперы идентификаторов фич карты и ключа загрузки данных.
///
/// Вынесено из map_state_fields.dart (часть map_widget.dart), чтобы
/// логика тестировалась без виджета и контроллера карты.
library;

import 'package:flutter/foundation.dart';

import '../../poi/models/poi.dart';
import '../../trails/models/trail.dart';

/// Разбор составного id фичи карты («локация/poi-XX») на пару
/// «локация, исходный id»; null — id не составной или битый.
(String, String)? splitNamespacedFeatureId(String? featureId) {
  if (featureId == null || featureId.isEmpty) {
    return null;
  }

  final slash = featureId.lastIndexOf('/');

  if (slash <= 0 || slash == featureId.length - 1) {
    return null;
  }

  return (
    featureId.substring(0, slash),
    featureId.substring(slash + 1),
  );
}

/// Индекс POI с исходным id среди загруженных (параллельные списки);
/// -1 — не найден. [restrictToLocation] ищет только в [locationId]
/// (режим «все регионы»).
int findPoiIndexById(
  List<Poi> pois,
  List<String> poiLocations,
  String id, {
  bool restrictToLocation = false,
  String? locationId,
}) {
  for (var i = 0; i < pois.length; i++) {
    if (pois[i].id == id &&
        (!restrictToLocation || poiLocations[i] == locationId)) {
      return i;
    }
  }

  return -1;
}

/// Индекс маршрута с исходным id среди загруженных — как
/// [findPoiIndexById], но для источника `trails`.
int findTrailIndexById(
  List<Trail> trails,
  List<String> trailLocations,
  String id, {
  bool restrictToLocation = false,
  String? locationId,
}) {
  for (var i = 0; i < trails.length; i++) {
    if (trails[i].id == id &&
        (!restrictToLocation || trailLocations[i] == locationId)) {
      return i;
    }
  }

  return -1;
}

/// Эффективная локация карты: явный параметр виджета приоритетнее
/// текущей выбранной локации.
String effectiveIslandId(String? widgetIslandId, String currentIslandId) {
  return widgetIslandId ?? currentIslandId;
}

/// Ключ загрузки данных карты: в режиме «все регионы» пакет общий
/// для всех локаций (`*`), иначе — ключ конкретной локации.
///
/// Язык контента входит в ключ: названия точек живут только в БД
/// (content_meta.title выбранного языка), поэтому смена locale обязана
/// перечитать данные — иначе подписи на карте остаются на прежнем языке.
String effectiveIslandKey({
  required bool showAllRegions,
  required String islandId,
  required String contentLang,
}) {
  final scope = showAllRegions ? '*' : islandId;
  return '$scope@$contentLang';
}

/// Масштаб полей платформенных контролов: Android принимает пиксели,
/// iOS — пункты, web margins не поддержаны (масштаб 1).
double controlsPxScale({
  required bool isWeb,
  required TargetPlatform platform,
  double? devicePixelRatio,
}) {
  if (isWeb || platform != TargetPlatform.android) {
    return 1;
  }

  return devicePixelRatio ?? 1;
}
