part of 'map_widget.dart';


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
final Map<String, String> _poiIconAssets = {
  for (final entry in kPoiCategories.entries)
    if (entry.value.mapIcon != null) entry.key: entry.value.mapIcon!,
};

/// Имя иконки-фолбэка для POI без категории.
const String _poiDefaultIconName = 'poi-default';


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
  String defaultIcon = _poiDefaultIconName,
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

/// Кеш байтов SDF-иконок между открытиями карты.
///
/// Иконки одинаковы для всех островов, поэтому PNG читаются
/// с диска/из сети только один раз за сессию.
/// Очищается при `MapWidget.dispose` если нужно.
final Map<String, ByteData> _iconDataCache = {};


/// Методы построения свойств слоёв карты: маркеры POI (шарики,
/// иконки, подписи), линии маршрутов и их casing-подложка.
///
/// Вынесены из `_MapWidgetState` в отдельный файл, чтобы уменьшить
/// размер основного файла карты.
mixin _MapLayersMixin on _MapStateFields {

  /// Цвет иконки POI.
  ///
  /// Чистая функция вынесена в `map_layer_expressions.dart` и покрыта
  /// тестом (test/map_layer_expressions_test.dart).
  dynamic _poiIconColor() {
    return poiIconColorExpression(widget.highlightPoiId);
  }

  /// Имя иконки POI по категории.
  ///
  /// match-выражение строит [buildPoiIconImageExpression] —
  /// чистая функция отдельно от виджета, покрыта тестом
  /// (`test/map_layers_test.dart`).
  dynamic _poiIconImage() {

    return buildPoiIconImageExpression(
      _usedIconCategories,
      _poiIconAssets,
    );
  }


  /// Множитель размера маркеров для текущего острова.
  ///
  /// Например, на Гемилере остров маленький и стартовая камера
  /// приближена (zoom ~16), из-за чего маркеры выглядят крупнее,
  /// чем на других островах. Компенсируем это уменьшением базового
  /// размера. Значение берётся из манифеста локации
  /// (`poiScaleFactor`), а не хардкодится по id.
  double get _poiScaleFactor =>
      _manifest?.poiScaleFactor ?? 1.0;

  /// Множитель размера подписей POI.
  ///
  /// Отдельный от маркеров: текст не уменьшается так сильно, как
  /// маркеры (например, на Гемилере), иначе подписи становятся
  /// мелкими и размытыми (SDF-глифы при 7-8px сливаются).
  /// Задаётся в манифесте (`poiLabelScaleFactor`).
  double get _poiLabelScaleFactor =>
      _manifest?.poiLabelScaleFactor ?? 1.0;

  /// Интерполяция размера подписей POI по зуму карты.
  ///
  /// Чистая функция вынесена в `map_layer_expressions.dart`.
  List<Object?> _poiLabelTextSize() {
    return poiLabelTextSizeExpression(_poiLabelScaleFactor);
  }

  /// Размер иконки POI (выделенная — крупнее).
  ///
  /// Интерполируется по zoom: при отдалении карты иконки
  /// уменьшаются, при приближении — растут.
  ///
  /// ВАЖНО: maplibre допускает только ОДНУ zoom-интерполяцию на
  /// выражение и она должна быть на верхнем уровне. Поэтому
  /// `interpolate` оборачивает `match`, а не наоборот.
  dynamic _poiIconSize() {

    final factor = _poiScaleFactor;

    return _zoomScaled(
      poiDefaultIconSize * factor,
      highlightValue: poiHighlightIconSize * factor,
    );
  }

  /// Радиус шарика-подложки POI (выделенный — крупнее).
  ///
  /// Интерполируется по zoom вместе с иконкой.
  dynamic _poiBallRadius() {

    final factor = _poiScaleFactor;

    return _zoomScaled(
      poiDefaultBallRadius * factor,
      highlightValue: poiHighlightBallRadius * factor,
    );
  }

  /// Интерполяция размера/радиуса по зуму карты.
  ///
  /// Интерполяция размера/радиуса по зуму карты.
  ///
  /// При отдалении карты значки уменьшаются, при приближении —
  /// заметно растут (в 2 раза от zoom 9 до zoom 21). Если задан
  /// выделенный POI — внутри подставляется match по id.
  ///
  /// Чистая функция вынесена в `map_layer_expressions.dart` и покрыта
  /// тестом (test/map_layer_expressions_test.dart).
  dynamic _zoomScaled(
    double base, {
    double? highlightValue,
  }) {
    return zoomScaledExpression(
      base,
      highlightValue: highlightValue,
      highlightId: widget.highlightPoiId,
    );
  }


  /// Полный набор свойств слоя иконок POI.
  ///
  /// Используется и при создании слоя, и при перекраске выделения
  /// через [setLayerProperties]. ВАЖНО: контроллер сериализует
  /// свойства с `skipNulls: false`, а плагин web для каждого поля
  /// сначала пробует setPaintProperty, при падении — setLayoutProperty.
  /// Если оставить какое-то поле null (как было при передаче
  /// частичного `SymbolLayerProperties(iconColor, iconSize)`), плагин
  /// вызовет `setLayoutProperty('icon-image', null)` и maplibre
  /// СБРОСИТ иконку в дефолт. Поэтому всегда передаём полный набор.
  SymbolLayerProperties _poiIconLayerProperties() {

    return SymbolLayerProperties(
      iconImage: _poiIconImage(),
      iconSize: _poiIconSize(),
      iconColor: mapWhiteColor,
      iconHaloColor: mapWhiteColor,
      iconHaloWidth: 0.0,
      iconHaloBlur: 0.0,
      iconAllowOverlap: true,
      iconAnchor: 'center',
      // Прослушанные точки — приглушенная иконка (1b).
      iconOpacity: buildPoiIconOpacityExpression(),
    );
  }


  /// Цвет шарика-подложки POI.
  ///
  /// Избранные точки (свойство `isFavorite`) рисуются сигнальным оранжевым
  /// цветом звезды избранного, остальные — стандартным или
  /// выделенным через [MapWidget.highlightPoiId].
  dynamic _poiBallColor() {
    return buildPoiBallColorExpression(_poiIconColor());
  }

  /// Цвет обводки шарика POI: у избранных — глубокий терракот
  /// (сигнальная кайма, как у залитой звезды избранного),
  /// у остальных — белая.
  dynamic _poiBallStrokeColor() => buildPoiBallStrokeColorExpression();

  /// Полный набор свойств слоя цветных шариков-подложек POI.
  ///
  /// Шарик — заливка цветом категории (выделенная — сигнальная,
  /// избранная — сигнальная) с белой/терракотовой обводкой. Иконка
  /// (белый силуэт) рисуется поверх в центре шарика, поэтому
  /// сам маркер читается как «цветной кружок с белой пиктограммой»
  /// и не теряется на карте любого фона.
  CircleLayerProperties _poiBallLayerProperties() {

    return CircleLayerProperties(
      circleColor: _poiBallColor(),
      circleRadius: _poiBallRadius(),
      circleStrokeColor: _poiBallStrokeColor(),
      circleStrokeWidth: 2.0,
      circleOpacity: 1.0,
    );
  }

  /// Радиус сигнального ободка избранного POI.
  ///
  /// Чуть больше шарика-подложки, чтобы ободок читался как кайма
  /// вокруг маркера. Скалится по зуму вместе с шариком, чтобы
  /// зазор оставался постоянным на любом масштабе.
  dynamic _poiFavoriteRingRadius() {

    final factor = _poiScaleFactor;

    return _zoomScaled(
      (poiDefaultBallRadius + 5) * factor,
      highlightValue: (poiHighlightBallRadius + 5) * factor,
    );
  }

  /// Полный набор свойств слоя сигнального ободка избранных POI.
  ///
  /// Прозрачный круг с терракотовой обводкой, рисуется ПОВЕРХ шарика
  /// (но под иконкой), чтобы не перекрывать белую пиктограмму.
  CircleLayerProperties _poiFavoriteRingLayerProperties() {

    return CircleLayerProperties(
      circleColor: mapTransparentColor,
      circleRadius: _poiFavoriteRingRadius(),
      circleStrokeColor: poiFavoriteRingColor,
      circleStrokeWidth: 2.0,
      circleOpacity: 1.0,
    );
  }


  /// Полный набор свойств слоя `trail-lines`.
  ///
  /// Нужен и при СОЗДАНИИ слоя (map_overlays), и при перекраске
  /// подсветки (map_camera): `setLayerProperties` у maplibre_gl
  /// стирает непереданные свойства (lineCap/lineJoin → null),
  /// поэтому набор обязан быть полным в обоих местах. Раньше
  /// два списка были скопированы — правка одного расходилась с другим.
  LineLayerProperties _trailLineLayerProperties() {

    return LineLayerProperties(
      lineColor: _trailLineColor(),
      lineWidth: _trailLineWidth(),
      lineOpacity: 0.95,
      lineCap: 'round',
      lineJoin: 'round',
    );
  }

  /// Цвет линии маршрутов на карте.
  ///
  /// Если задан [MapWidget.highlightTrailId] — выбранный
  /// маршрут красится ярким цветом, а все остальные —
  /// приглушённым. Иначе каждый маршрут получает свой цвет
  /// из [trailPalette], чтобы накладывающиеся маршруты
  /// оставались различимыми.
  dynamic _trailLineColor() {
    return buildTrailLineColorExpression(
      trails: _trails,
      trailLocations: _trailLocations,
      showAllRegions: _showAllRegions,
      highlightId: widget.highlightTrailId,
    );
  }


  /// Толщина линии маршрута, zoom-зависимая (как у дорог в стиле):
  /// на отдалении линии тонкие, при приближении — толще.
  dynamic _trailLineWidth() => buildTrailLineWidthExpression();


  /// Толщина белой подложки (casing) под линией маршрута.
  dynamic _trailCasingWidth() => buildTrailCasingWidthExpression();


  // ------------------------------------------------------------------
  //  Кластеризация (только в режиме «все регионы»)
  // ------------------------------------------------------------------

  /// Радиус кластерного кружка — 3 шага по числу объектов
  /// (B4.4, 8-й проход): ≤10 — маленький, ≤50 — средний, дальше —
  /// крупный (см. _poiClusterLayerProperties). При zoom ≥
  /// clusterMaxZoom кластеры уже не видны, интерполяция не нужна.

  /// Свойства слоя кластерных кружков: размер по числу точек
  /// (3 шага, B4.4).
  CircleLayerProperties _poiClusterLayerProperties() {
    return CircleLayerProperties(
      circleColor: clusterCircleColor,
      circleRadius: buildClusterRadiusExpression(),
      circleStrokeColor: mapWhiteColor,
      circleStrokeWidth: 2.0,
      circleOpacity: 1.0,
    );
  }

  /// Свойства слоя текста с числом объектов в кластере:
  /// 12 px bold (B4.4).
  SymbolLayerProperties _poiClusterCountProperties() {
    return SymbolLayerProperties(
      textField: ['get', 'point_count_abbreviated'],
      textFont: ['NotoSans'],
      textSize: 12,
      textColor: mapWhiteColor,
      textAnchor: 'center',
      textAllowOverlap: true,
      iconAllowOverlap: true,
      iconAnchor: 'center',
    );
  }
}
