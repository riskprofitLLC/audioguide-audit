/// Чистая логика оверлеев карты: сборка GeoJSON-фич, сглаживание
/// треков, выражения слоёв и иконки POI.
///
/// Вынесено из `map_widget.dart` (части map_feature_data /
/// map_trail_smoothing / map_layers / map_taps): функции не зависят
/// от виджета и контроллера карты, поэтому тестируются напрямую.
library;

import 'dart:math';

import '../../poi/models/poi.dart';
import '../../poi/utils/poi_category.dart';
import '../../trails/models/trail.dart';
import '../../trails/models/trail_point.dart';
import '../../gps/services/location_service.dart';
import 'map_layer_expressions.dart';


/// Геометрия маршрута: LineString для одной линии, MultiLineString —
/// для сети веток. Каждая ветка сглаживается Catmull-Rom отдельно,
/// чтобы между ветками не появлялись ложные соединяющие кривые.
Map<String, dynamic> trailGeometry(
  Trail trail,
) {

  final segments = trail.segments
      .map(smoothTrailCoordinates)
      .toList();

  if (segments.length == 1) {

    return {
      'type': 'LineString',
      'coordinates': segments.first,
    };
  }

  return {
    'type': 'MultiLineString',
    'coordinates': segments,
  };
}


/// Сглаживает ломаную маршрута так, чтобы она выглядела гладкой
/// кривой, а не «нарисованной ребёнком» ломаной.
///
/// Алгоритм выбирается по плотности точек трека:
///
/// * **Плотный трек** (средний шаг < 40 м, напр. Гемилер — дороги
///   OSM с шумом: микро-зигзаги в несколько метров и градусов):
///   кривая Catmull-Rom проходит ЧЕРЕЗ каждую шумную вершину,
///   и линия «дёргается» из множества мелких отрезков. Поэтому
///   применяется стандартный картографический пайплайн:
///   1. [simplifyTrailPoints] — Douglas-Peucker с порогом 2 м
///      убирает шум, сохраняя форму маршрута;
///   2. [chaikinSmooth] — итеративное срезание углов (Chaikin):
///      шумные вершины НЕ сохраняются, итоговая кривая плавная.
///
/// * **Разряженный трек** (средний шаг >= 40 м —
///   OSRM-маршруты с шагом ~150 м, шума нет): Chaikin срезал бы
///   реальные повороты (до 26 м отклонения), поэтому используется
///   Catmull-Rom — плавная кривая, проходящая через вершины.
List<List<double>> smoothTrailCoordinates(
  List<TrailPoint> points,
) {

  if (points.length < 3) {

    return points
        .map((p) => [p.longitude, p.latitude])
        .toList();
  }

  final dense = isDenseTrail(points);

  if (!dense) {

    return catmullRomSmooth(points, 6);
  }

  final simplified = simplifyTrailPoints(points, toleranceMeters: 2.0);

  if (simplified.length < 3) {

    return simplified
        .map((p) => [p.longitude, p.latitude])
        .toList();
  }

  return chaikinSmooth(simplified, 3);
}


/// Средний шаг точек трека в метрах.
double trailStepMeters(List<TrailPoint> points) {

  var total = 0.0;

  for (var i = 0; i < points.length - 1; i++) {

    total += LocationService.distanceMeters(
      points[i].latitude,
      points[i].longitude,
      points[i + 1].latitude,
      points[i + 1].longitude,
    );
  }

  return total / (points.length - 1);
}


/// Плотный трек (точки ближе ~40 м) — считаем, что это дороги OSM
/// с шумом, где нужны упрощение + Chaikin.
bool isDenseTrail(List<TrailPoint> points) {

  return trailStepMeters(points) < 40.0;
}


/// Геометрия маршрута для GeoJSON (обёртка [trailGeometry] для тестов).
Map<String, dynamic> buildTrailGeometry(
  Trail trail,
) {

  return trailGeometry(trail);
}


/// Сглаживание ломаной кривой Catmull-Rom для разряженных треков.
///
/// На каждый отрезок добавляется [subdivisions] промежуточных
/// точек. Кривая проходит через каждую исходную вершину (в
/// разряженных треках шума нет), углы скругляются.
List<List<double>> catmullRomSmooth(
  List<TrailPoint> points,
  int subdivisions,
) {

  final result = <List<double>>[
    [points.first.longitude, points.first.latitude],
  ];

  for (var i = 0; i < points.length - 1; i++) {

    final p0 = points[(i - 1).clamp(0, points.length - 1)];
    final p1 = points[i];
    final p2 = points[i + 1];
    final p3 = points[(i + 2).clamp(0, points.length - 1)];

    for (var s = 1; s <= subdivisions; s++) {

      final t = s / subdivisions;

      final lon = catmullRom(p0.longitude, p1.longitude,
          p2.longitude, p3.longitude, t);

      final lat = catmullRom(p0.latitude, p1.latitude,
          p2.latitude, p3.latitude, t);

      result.add([lon, lat]);
    }
  }

  return result;
}


/// Значение кривой Catmull-Rom в точке [t] (0..1) для четырёх
/// контрольных точек [p0]..[p3] (сегмент между [p1] и [p2]).
double catmullRom(
  double p0,
  double p1,
  double p2,
  double p3,
  double t,
) {

  final t2 = t * t;

  final t3 = t2 * t;

  return 0.5 * (
    (2 * p1) +
    (-p0 + p2) * t +
    (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 +
    (-p0 + 3 * p1 - 3 * p2 + p3) * t3
  );
}


/// Упрощение ломаной Douglas-Peucker в локальной равнопромежуточной
/// проекции (метры). Точки, отклоняющиеся от текущего упрощения
/// меньше [toleranceMeters], отбрасываются.
///
/// Реализация ИТЕРАТИВНАЯ (явный стек диапазонов): рекурсивная
/// на патологических треках имела глубину ~ числа точек и рисковала
/// `StackOverflowError` на длинных треках.
List<TrailPoint> simplifyTrailPoints(
  List<TrailPoint> points, {
  required double toleranceMeters,
}) {

  if (points.length < 3) {

    return points;
  }

  final refLat = (points.first.latitude +
      points.last.latitude) / 2.0;

  final cosLat = cos(refLat * pi / 180.0);

  double toX(double lon) => lon * 111320.0 * cosLat;

  double toY(double lat) => lat * 110540.0;

  double distToSegment(
    TrailPoint p,
    TrailPoint a,
    TrailPoint b,
  ) {

    final px = toX(p.longitude);
    final py = toY(p.latitude);
    final ax = toX(a.longitude);
    final ay = toY(a.latitude);
    final bx = toX(b.longitude);
    final by = toY(b.latitude);

    final dx = bx - ax;
    final dy = by - ay;

    if (dx == 0 && dy == 0) {

      return sqrt(
        (px - ax) * (px - ax) + (py - ay) * (py - ay),
      );
    }

    final t = ((px - ax) * dx + (py - ay) * dy) /
        (dx * dx + dy * dy).clamp(1e-12, double.infinity);

    final c = t.clamp(0.0, 1.0);

    final cx = ax + c * dx;
    final cy = ay + c * dy;

    return sqrt(
      (px - cx) * (px - cx) + (py - cy) * (py - cy),
    );
  }

  // Точки, оставленные упрощением (первая и последняя — всегда).
  final keep = List<bool>.filled(points.length, false);

  keep[0] = true;

  keep[points.length - 1] = true;

  // Стек диапазонов вместо рекурсии: (start, end) — сегменты,
  // которые ещё нужно проверить. Рекурсивная версия на
  // патологических треках имела глубину ~ числа точек.
  final stack = <(int, int)>[(0, points.length - 1)];

  while (stack.isNotEmpty) {

    final (start, end) = stack.removeLast();

    if (end - start < 2) {

      continue;
    }

    var maxDist = 0.0;

    var index = start;

    for (var i = start + 1; i < end; i++) {

      final d = distToSegment(
        points[i],
        points[start],
        points[end],
      );

      if (d > maxDist) {

        maxDist = d;

        index = i;
      }
    }

    if (maxDist > toleranceMeters) {

      keep[index] = true;

      stack.add((start, index));

      stack.add((index, end));
    }
  }

  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}


/// Срезание углов по алгоритму Chaikin: каждая итерация заменяет
/// вершину [p] двумя точками на 25% и 75% каждого прилегающего
/// ребра. Кривая сходится к плавной линии и не проходит через
/// исходные (шумные) вершины.
List<List<double>> chaikinSmooth(
  List<TrailPoint> points,
  int iterations,
) {

  var pts = points
      .map((p) => [p.longitude, p.latitude])
      .toList();

  for (var it = 0; it < iterations; it++) {

    if (pts.length < 3) {

      break;
    }

    final out = <List<double>>[pts.first];

    for (var i = 0; i < pts.length - 1; i++) {

      final p = pts[i];
      final q = pts[i + 1];

      out.add([
        p[0] + 0.25 * (q[0] - p[0]),
        p[1] + 0.25 * (q[1] - p[1]),
      ]);
      out.add([
        p[0] + 0.75 * (q[0] - p[0]),
        p[1] + 0.75 * (q[1] - p[1]),
      ]);
    }

    out.add(pts.last);
    pts = out;
  }

  return pts;
}


/// FeatureCollection точек интереса для карты.
Map<String, dynamic> poiFeatureCollection(
  List<Poi> pois,
  List<String> poiLocations, {
  bool namespaced = false,
  Set<String>? favoriteKeys,
  Set<String>? listenedKeys,
}) {

  // Нумерация достопримечательностей на карте. Если у точек острова
  // явно задано поле `number` в poi.json — используем его. Точки без
  // номера подписываются без префикса «N. ». Если же поле `number`
  // не задано ни у одной точки — нумерация берётся
  // из порядка следования в poi.json.
  //
  // В режиме «все регионы» сквозная нумерация по всему каталогу
  // бессмысленна, поэтому используются только явные `number`.
  final useExplicitNumbers =
      namespaced || pois.any((poi) => poi.number != null);

  return {
    'type': 'FeatureCollection',
    'features': [
      for (var i = 0; i < pois.length; i++)
        poiFeature(
          pois[i],
          poiLocations[i],
          // Номер без явного `number` — позиция в poi.json (индекс
          // цикла, а не indexOf: O(n²) на каждой пересборке
          // источника `pois`, включая переключение звезды).
          useExplicitNumbers ? pois[i].number : i + 1,
          namespaced: namespaced,
          // Ключ избранного у POI на карте — «локация/poi-XX»,
          // тот же, что и на странице деталей (`$islandId/$itemId`).
          isFavorite: favoriteKeys
                  ?.contains('${poiLocations[i]}/${pois[i].id}') ??
              false,
          // «Прослушано» (1b, 12-й проход): тот же формат ключа
          // «локация/poi-XX», что и у listenedSetProvider.
          isListened: listenedKeys
                  ?.contains('${poiLocations[i]}/${pois[i].id}') ??
              false,
        ),
    ],
  };
}


/// Одна GeoJSON-фича точки интереса.
///
/// В режиме «все регионы» id фичи составной — `локация/poi-XX`,
/// т.к. исходные id повторяются в каждой локации. Исходный id
/// сохраняется в `poiId`, локация — в `locationId`.
Map<String, dynamic> poiFeature(
  Poi poi,
  String locationId,
  int? number, {
  bool namespaced = false,
  bool isFavorite = false,
  bool isListened = false,
}) {

  final featureId = namespaced ? '$locationId/${poi.id}' : poi.id;

  // Название только из БД: без записи в content_meta подписи на карте
  // нет вовсе (пустая строка), бундловый дубль не показываем.
  final title = poi.title ?? '';
  final label = number != null ? '$number. $title' : title;

  return {

    'type': 'Feature',

    'id': featureId,

    'properties': {
      'id': featureId,
      'poiId': poi.id,
      'locationId': locationId,
      'title': title,
      'number': number,
      'label': label,
      'description': poi.description ?? '',
      'category': poi.category ?? '',
      'isFavorite': isFavorite,
      'isListened': isListened,
    },

    'geometry': {
      'type': 'Point',
      'coordinates': [
        poi.longitude,
        poi.latitude,
      ],
    },
  };
}


/// FeatureCollection выделенной точки интереса для слоёв
/// `poi-highlight-halo` и `poi-highlight-pulse`.
///
/// Пустая коллекция, если точка не задана.
Map<String, dynamic> highlightPoiFeatureCollection(
  Poi? poi,
) {

  if (poi == null) {

    return {
      'type': 'FeatureCollection',
      'features': <Map<String, dynamic>>[],
    };
  }

  return {
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',

        'id': poi.id,

        'properties': {
          'id': poi.id,
        },

        'geometry': {
          'type': 'Point',
          'coordinates': [
            poi.longitude,
            poi.latitude,
          ],
        },
      },
    ],
  };
}


/// FeatureCollection маршрутов для карты.
Map<String, dynamic> trailFeatureCollection(
  List<Trail> trails,
  List<String> trailLocations, {
  bool namespaced = false,
}) {

  return {
    'type': 'FeatureCollection',
    'features': [
      for (var i = 0; i < trails.length; i++)
        trailFeature(trails[i], trailLocations[i], namespaced),
    ],
  };
}


/// Одна GeoJSON-фича маршрута.
///
/// Как и у POI: в режиме «все регионы» id фичи составной
/// (`локация/trail-XX`), исходный id — в `trailId`.
Map<String, dynamic> trailFeature(
  Trail trail,
  String locationId,
  bool namespaced,
) {

  final featureId = namespaced ? '$locationId/${trail.id}' : trail.id;

  return {

    'type': 'Feature',

    'id': featureId,

    'properties': {
      'id': featureId,
      'trailId': trail.id,
      'locationId': locationId,
      'name': trail.name,
      'description': trail.description ?? '',
    },

    'geometry': trailGeometry(trail),
  };
}


// Публичные обёртки сборки фич для юнит-тестов: реализации остаются
// приватными и общими с картой, тесты получают чистую сборку GeoJSON.

/// FeatureCollection точек интереса для источника `pois`.
Map<String, dynamic> buildPoiFeatureCollection(
  List<Poi> pois,
  List<String> poiLocations, {
  bool namespaced = false,
  Set<String>? favoriteKeys,
  Set<String>? listenedKeys,
}) {

  return poiFeatureCollection(
    pois,
    poiLocations,
    namespaced: namespaced,
    favoriteKeys: favoriteKeys,
    listenedKeys: listenedKeys,
  );
}

/// FeatureCollection выделенной точки (`poi-highlight`).
Map<String, dynamic> buildHighlightPoiFeatureCollection(
  Poi? poi,
) {

  return highlightPoiFeatureCollection(poi);
}

/// FeatureCollection маршрутов для источника `trails`.
Map<String, dynamic> buildTrailFeatureCollection(
  List<Trail> trails,
  List<String> trailLocations, {
  bool namespaced = false,
}) {

  return trailFeatureCollection(
    trails,
    trailLocations,
    namespaced: namespaced,
  );
}

/// Выражение цвета шарика POI (1b, 12-й проход): избранное
/// главнее прослушанного (сигнальная звезда не гаснет), дальше —
/// приглушение прослушанных, затем категория/выделение.
///
/// Чистая функция — покрыта тестом (map_layers_test).
dynamic buildPoiBallColorExpression(dynamic categoryColor) {
  return [
    'case',
    ['get', 'isFavorite'],
    poiFavoriteColor,
    ['get', 'isListened'],
    poiListenedColor,
    categoryColor,
  ];
}


/// Выражение прозрачности иконки POI: прослушанные — приглушены
/// (1b). Чистая функция — покрыта тестом.
dynamic buildPoiIconOpacityExpression() {
  return [
    'case',
    ['get', 'isListened'],
    poiListenedIconOpacity,
    1.0,
  ];
}

/// Категория POI -> имя файла SDF-иконки в `assets/map_icons/` —
/// берётся из ЕДИНОЙ таблицы категорий (poi_category.dart):
/// карта, легенда и hero-плейсхолдер берают иконки из одного
/// источника и не расходятся (P0-8, 5-й проход).
final Map<String, String> poiIconAssets = {
  for (final entry in kPoiCategories.entries)
    if (entry.value.mapIcon != null) entry.key: entry.value.mapIcon!,
};

/// Имя иконки-фолбэка для POI без категории.
const String poiDefaultIconName = 'poi-default';


/// Строит match-выражение style-spec для иконки POI по категории.
///
/// [usedCategories] — категории, реально встречающиеся на карте
/// (регистрируются и матчатся только они: на web каждый addImage —
/// платформенный roundtrip, лишние иконки задерживают маркеры),
/// [iconAssets] — карта «категория → файл иконки»,
/// [defaultIcon] — имя иконки-фолбэка для точек без категории.
///
/// Если НИ одна из [usedCategories] не входит в [iconAssets],
/// match-пары не образуются, и выражение выродилось бы в
/// невалидное `['match', input, default]` — maplibre не принимает
/// match без пар, слой иконок падал бы целиком. В этом случае
/// возвращается просто имя иконки-фолбэка.
dynamic buildPoiIconImageExpression(
  Set<String> usedCategories,
  Map<String, String> iconAssets, {
  String defaultIcon = poiDefaultIconName,
}) {

  final args = <dynamic>[
    'match',
    ['get', 'category'],
  ];

  iconAssets.forEach((category, fileName) {

    if (!usedCategories.contains(category)) {
      return;
    }

    args.add(category);

    args.add('poi-$category');
  });

  // Ни одной пары «категория → иконка» — вырожденный match
  // невалиден, отдаём фолбэк напрямую.
  if (args.length == 2) {

    return defaultIcon;
  }

  args.add(defaultIcon);

  return args;
}

/// Останавливать ли плеер после закрытия шторки POI (A4, 10-й
/// проход).
///
/// Раньше закрытие шторки глушило ЛЮБОЙ играющий трек: автогид
/// или вручную запущенный рассказ другой точки умирал от того,
/// что пользователь просто заглянул в карточку и закрыл её.
/// Аудиогид — фон путешествия: остановка — только явная.
/// Глушим трек ТОЛЬКО если играет файл именно этой точки.
bool shouldStopAfterPoiSheetClose(
  String? currentFile,
  Poi poi,
  String locationId,
) {
  if (currentFile == null || poi.audioPath == null) {
    return false;
  }

  return currentFile == poi.audioAssetPath(locationId);
}
