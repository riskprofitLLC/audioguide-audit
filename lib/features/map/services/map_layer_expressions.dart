/// Чистые style-spec выражения слоёв карты: цвет иконки POI,
/// размер подписей, зум-интерполяция размеров.
///
/// Вынесено из `map_layers.dart` (часть `map_widget.dart`): выражения
/// зависят только от выделенной точки и множителей манифеста, поэтому
/// строятся и проверяются без виджета и без MapLibre-контроллера.
library;

import '../../../app/theme.dart';
import '../../trails/models/trail.dart';

/// Цвет шарика POI по умолчанию — морской синий.
final String poiDefaultColor = AppColors.mapHex(AppColors.mapPoi);

/// Цвет выделенной точки интереса — сигнальный.
final String poiHighlightColor = AppColors.mapHex(AppColors.signal);

/// Прозрачность иконки прослушанного POI.
const double poiListenedIconOpacity = 0.55;

/// Размер иконки POI, выделенного через `highlightPoiId`.
const double poiHighlightIconSize = 0.12;

/// Размер обычной иконки POI.
const double poiDefaultIconSize = 0.1;

/// Радиус цветного шарика-подложки выделенного POI.
const double poiHighlightBallRadius = 19;

/// Радиус цветного шарика-подложки обычного POI.
const double poiDefaultBallRadius = 16;

/// Полностью прозрачная заливка (ободок избранного рисует только
/// кольцо). Осознанный литерал: [AppColors.mapHex] отбрасывает
/// альфу, поэтому прозрачность им не выражается — заливка обязана
/// оставаться строкой MapLibre с альфой.
const String mapTransparentColor = '#00000000';

/// Выражение цвета иконки POI: выделенная точка — ярким цветом,
/// остальные — стандартным. Без выделения — просто цвет.
dynamic poiIconColorExpression(String? highlightId) {
  if (highlightId == null || highlightId.isEmpty) {
    return poiDefaultColor;
  }

  return [
    'match',
    ['get', 'poiId'],
    highlightId,
    poiHighlightColor,
    poiDefaultColor,
  ];
}

/// Интерполяция размера подписей POI по зуму карты.
///
/// Подписи масштабируются вместе с маркерами: на удалении
/// уменьшаются, при приближении растут (до 21px на zoom 18).
/// [factor] — множитель из манифеста (`poiLabelScaleFactor`).
List<Object?> poiLabelTextSizeExpression(double factor) {
  return [
    'interpolate',
    ['linear'],
    ['zoom'],
    9,
    9 * factor,
    12,
    12 * factor,
    15,
    15 * factor,
    18,
    21 * factor,
    21,
    18 * factor,
  ];
}

/// Интерполяция размера/радиуса по зуму карты.
///
/// При отдалении карты значки уменьшаются, при приближении —
/// заметно растут (в 2 раза от zoom 9 до zoom 21). Если задан
/// выделенный POI — внутри подставляется match по id.
///
/// ВАЖНО: maplibre допускает только ОДНУ zoom-интерполяцию на
/// выражение и она должна быть на верхнем уровне, поэтому
/// `interpolate` оборачивает `match`, а не наоборот.
dynamic zoomScaledExpression(
  double base, {
  double? highlightValue,
  String? highlightId,
}) {
  final dynamic atZoom =
      (highlightValue != null && highlightId != null && highlightId.isNotEmpty)
      ? [
          'match',
          ['get', 'poiId'],
          highlightId,
          highlightValue,
          base,
        ]
      : base;

  return [
    'interpolate',
    ['linear'],
    ['zoom'],
    9,
    ['*', atZoom, 0.25],
    12,
    ['*', atZoom, 0.7],
    15,
    atZoom,
    18,
    ['*', atZoom, 1.4],
    21,
    ['*', atZoom, 3.0],
  ];
}

// ---------------------------------------------------------------------------
// Цвета и выражения слоёв маршрутов, кластеров и маркера пользователя.
// Вынесены из map_layers.dart / map_overlays.dart — чистые функции.
// ---------------------------------------------------------------------------

/// Цвет маршрута по умолчанию (когда ни один не выделен).
final String trailDefaultColor = AppColors.mapHex(AppColors.mapTrail);

/// Цвет выделенного маршрута.
final String trailHighlightColor = AppColors.mapHex(AppColors.mapTrail);

/// Цвет остальных маршрутов, когда один выделен.
final String trailMutedColor = AppColors.mapHex(AppColors.mapTrailMuted);

/// Палитра маршрутов, когда ни один не выделен (единый стиль).
final List<String> trailPalette = [AppColors.mapHex(AppColors.mapTrail)];

/// Цвет шарика избранного POI (сигнальный).
final String poiFavoriteColor = AppColors.mapHex(AppColors.signal);

/// Цвет ободка избранного POI (глубокий терракотовый).
final String poiFavoriteRingColor = AppColors.mapHex(AppColors.signalDark);

/// Цвет шарика прослушанного POI (выцветший пергамент).
final String poiListenedColor = AppColors.mapHex(AppColors.mapListened);

/// Белый обводок/гало маркеров и кластеров.
final String mapWhiteColor = AppColors.mapHex(AppColors.onScrim);

/// Цвет кластерного кружка — тот же морской синий, что у шариков POI.
final String clusterCircleColor = AppColors.mapHex(AppColors.mapPoi);

/// Цвет линии маршрутов: выделенный — ярким, остальные — приглушённо;
/// без выделения — match по id (в режиме «все регионы» — по составному
/// `локация/маршрут`, иначе исходные id).
dynamic buildTrailLineColorExpression({
  required List<Trail> trails,
  required List<String> trailLocations,
  required bool showAllRegions,
  String? highlightId,
}) {
  if (highlightId != null && highlightId.isNotEmpty) {
    return [
      'match',
      ['get', 'trailId'],
      highlightId,
      trailHighlightColor,
      trailMutedColor,
    ];
  }

  if (trails.isEmpty) {
    return trailDefaultColor;
  }

  final getKey = showAllRegions ? 'id' : 'trailId';

  String keyAt(int i) => showAllRegions
      ? '${trailLocations[i]}/${trails[i].id}'
      : trails[i].id;

  final args = <dynamic>[
    'match',
    ['get', getKey],
  ];

  for (var i = 0; i < trails.length; i++) {
    args.add(keyAt(i));
    args.add(trailPalette[i % trailPalette.length]);
  }

  args.add(trailDefaultColor);

  return args;
}

/// Толщина линии маршрута, zoom-зависимая.
List<Object> buildTrailLineWidthExpression() => const [
      'interpolate', ['linear'], ['zoom'],
      10, 0.75,
      14, 1.5,
      18, 2.5,
    ];

/// Толщина белой подложки (casing) под линией маршрута.
List<Object> buildTrailCasingWidthExpression() => const [
      'interpolate', ['linear'], ['zoom'],
      10, 2.0,
      14, 3.5,
      18, 5.0,
    ];

/// Цвет обводки шарика POI: у избранных — терракотовая кайма,
/// у остальных — белая.
dynamic buildPoiBallStrokeColorExpression() => [
      'case',
      ['get', 'isFavorite'],
      poiFavoriteRingColor,
      mapWhiteColor,
    ];

/// Радиус кластерного кружка — 3 шага по числу точек.
List<Object> buildClusterRadiusExpression() => const [
      'step', ['get', 'point_count'],
      16,
      11, 20,
      51, 26,
    ];

/// Радиус круга точности маркера пользователя (метры → пиксели).
///
/// MapLibre разрешает `zoom` только как вход верхнеуровневого
/// interpolate/step, поэтому кривая 2^z задана стопами по целым
/// зумам 12–22 (линейная интерполяция между ними даёт ≤6% ошибки);
/// ниже z12 работает пол 16 px. cos — в радианах.
List<Object> buildAccuracyRadiusExpression() {
  Object radiusAtZoom(int z) {
    final k = 256.0 * _pow2(z);

    return [
      'max',
      16,
      [
        '/',
        ['*', ['get', 'accuracy'], k],
        [
          '*',
          40075016.686,
          [
            'cos',
            ['*', ['get', 'lat'], ['/', ['pi'], 180]],
          ],
        ],
      ],
    ];
  }

  return [
    'interpolate',
    ['linear'],
    ['zoom'],
    for (var z = 12; z <= 22; z++) ...[z, radiusAtZoom(z)],
  ];
}

double _pow2(int z) {
  var result = 1.0;
  for (var i = 0; i < z; i++) {
    result *= 2;
  }
  return result;
}

/// Кадр пульса выделенной точки: радиус и прозрачность кольца
/// по фазе анимации t ∈ [0, 1].
({double radius, double opacity}) pulseFrame(double t) {
  return (radius: 14 + 22 * t, opacity: 0.6 * (1 - t));
}

/// Пора ли слать кадр пульса в платформенный канал (троттлинг ~80 мс).
bool shouldEmitPulseFrame(DateTime? last, DateTime now,
    {Duration minInterval = const Duration(milliseconds: 80)}) {
  if (last == null) {
    return true;
  }

  return now.difference(last) >= minInterval;
}
