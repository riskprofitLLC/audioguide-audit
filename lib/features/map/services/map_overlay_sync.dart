// Чистая логика сборки и сноса оверлеев карты (TASK MAP-LANG-SWITCH-RACE).
//
// Смена языка контента перечитывает точки и пересобирает оверлеи. Пока
// teardown одной пересборки шёл через await, вторая (быстрое ru↔en, уход
// на ?poi= и обратно) успевала добавить слои — и стиль получал ошибки:
//   * `Source "pois" cannot be removed while layer "poi-balls" is using it`;
//   * `layers.poi-highlight-halo: source "poi-highlight" not found`.
//
// Здесь живут правила, которые эти ошибки исключают, и координатор,
// который их применяет:
//   1) операции над стилем выполняются ИСКЛЮЧАЮЩЕ (одна за другой);
//   2) слой снимается РАНЬШЕ источника, на который он ссылается;
//   3) источник не удаляется, пока на него ссылается живой слой;
//   4) highlight-слои не добавляются без источника `poi-highlight`.

/// Слои оверлеев карты (маркеры POI, маршруты, маркер пользователя,
/// выделение точки).
///
/// V2 audit-code2: имена слоёв и источников живут ТОЛЬКО здесь. Сырые
/// литералы в виджетах разъезжались с этим планом — слой мог быть снят
/// по одному имени и создан по другому, а страж teardown не видел
/// расхождения.
const String kMapTrailCasingLayerId = 'trail-casing';
const String kMapTrailLinesLayerId = 'trail-lines';
const String kMapPoisClustersLayerId = 'pois-clusters';
const String kMapPoisClusterCountLayerId = 'pois-cluster-count';
const String kMapPoiBallsLayerId = 'poi-balls';
const String kMapPoiFavoriteRingLayerId = 'poi-favorite-ring';
const String kMapPoiIconsLayerId = 'poi-icons';
const String kMapPoiLabelsLayerId = 'poi-labels';
const String kMapUserAccuracyLayerId = 'user-position-accuracy';
const String kMapUserDotLayerId = 'user-position-dot';
const String kMapUserHeadingLayerId = 'user-position-heading';

/// Источники оверлеев карты.
const String kMapTrailsSourceId = 'trails';
const String kMapUserPositionSourceId = 'user-position';

/// Слои оверлеев карты (маркеры POI, маршруты, маркер пользователя,
/// выделение точки).
const List<String> kMapOverlayLayerIds = [
  kMapTrailCasingLayerId,
  kMapTrailLinesLayerId,
  kMapPoisClustersLayerId,
  kMapPoisClusterCountLayerId,
  kMapPoiBallsLayerId,
  kMapPoiFavoriteRingLayerId,
  kMapPoiIconsLayerId,
  kMapPoiLabelsLayerId,
  kMapHighlightHaloLayerId,
  kMapHighlightPulseLayerId,
  kMapUserAccuracyLayerId,
  kMapUserDotLayerId,
  kMapUserHeadingLayerId,
];

/// Источники оверлеев карты.
const List<String> kMapOverlaySourceIds = [
  kMapPoisSourceId,
  kMapTrailsSourceId,
  kMapHighlightSourceId,
  kMapUserPositionSourceId,
];

/// Источник выделенной точки (`?poi=`).
const String kMapHighlightSourceId = 'poi-highlight';

/// Слои выделенной точки: ореол и пульс.
const String kMapHighlightHaloLayerId = 'poi-highlight-halo';
const String kMapHighlightPulseLayerId = 'poi-highlight-pulse';

const List<String> kMapHighlightLayerIds = [
  kMapHighlightHaloLayerId,
  kMapHighlightPulseLayerId,
];

/// Источник точек карты.
const String kMapPoisSourceId = 'pois';

/// Какой источник держит каждый слой оверлеев.
///
/// Нужен guards'у удаления источника: maplibre отвергает `removeSource`,
/// если хоть один живой слой ещё ссылается на него.
const Map<String, String> kMapOverlayLayerSources = {
  kMapTrailCasingLayerId: kMapTrailsSourceId,
  kMapTrailLinesLayerId: kMapTrailsSourceId,
  kMapPoisClustersLayerId: kMapPoisSourceId,
  kMapPoisClusterCountLayerId: kMapPoisSourceId,
  kMapPoiBallsLayerId: kMapPoisSourceId,
  kMapPoiFavoriteRingLayerId: kMapPoisSourceId,
  kMapPoiIconsLayerId: kMapPoisSourceId,
  kMapPoiLabelsLayerId: kMapPoisSourceId,
  kMapHighlightHaloLayerId: kMapHighlightSourceId,
  kMapHighlightPulseLayerId: kMapHighlightSourceId,
};

/// Операция над стилем карты в плане сноса.
enum MapStyleOpKind { removeLayer, removeSource }

/// Одна операция плана: что делаем и с каким идентификатором.
class MapStyleOp {  const MapStyleOp(this.kind, this.id);

  final MapStyleOpKind kind;

  final String id;

  @override
  bool operator ==(Object other) =>
      other is MapStyleOp && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => '${kind.name}($id)';
}

/// Можно ли удалять источник: на него не должен ссылаться живой слой.
bool canRemoveOverlaySource(String sourceId, Set<String> layerIds) {
  for (final entry in kMapOverlayLayerSources.entries) {
    if (entry.value != sourceId) {
      continue;
    }

    if (layerIds.contains(entry.key)) {
      return false;
    }
  }

  return true;
}

/// План сноса оверлеев по фактическому состоянию стиля.
///
/// Правило: ВСЕ слои снимаются раньше ЛЮБОГО источника. Источник
/// попадает в план только если на него не ссылается живой слой —
/// иначе maplibre отвечает «cannot be removed while layer ... is using it».
List<MapStyleOp> planOverlayTeardown(
  Set<String> layerIds,
  Set<String> sourceIds,
) {
  final ops = <MapStyleOp>[];

  for (final id in kMapOverlayLayerIds) {
    if (layerIds.contains(id)) {
      ops.add(MapStyleOp(MapStyleOpKind.removeLayer, id));
    }
  }

  for (final id in kMapOverlaySourceIds) {
    if (!sourceIds.contains(id)) {
      continue;
    }

    if (!canRemoveOverlaySource(id, layerIds)) {
      continue;
    }

    ops.add(MapStyleOp(MapStyleOpKind.removeSource, id));
  }

  return ops;
}

/// Можно ли добавлять highlight-слои при текущем состоянии стиля.
bool canAddHighlightLayers(Set<String> sourceIds) =>
    sourceIds.contains(kMapHighlightSourceId);

/// Highlight-слои, которых в стиле ещё нет.
List<String> pendingHighlightLayers(Set<String> layerIds) => [
      for (final id in kMapHighlightLayerIds)
        if (!layerIds.contains(id)) id,
    ];

/// Максимум проходов сноса оверлеев.
///
/// Обычно хватает одного; дополнительные проходы разбирают частичный
/// сбой прошлой попытки (слой остался в стиле без источника).
const int kMaxTeardownPasses = 3;

/// Чтение состояния стиля карты — минимум для координатора оверлеев.
abstract class MapOverlayProbe {
  Future<Set<String>> getLayerIds();

  Future<Set<String>> getSourceIds();
}

/// Правка стиля карты: снятие слоёв и источников оверлеев.
abstract class MapOverlayEditor extends MapOverlayProbe {
  Future<void> removeLayer(String layerId);

  Future<void> removeSource(String sourceId);

  /// Создаёт пустой источник выделенной точки, если его в стиле нет.
  ///
  /// Базовая реализация отвечает `false` — тогда highlight-слои не
  /// добавляются вовсе (guard вместо addLayer в несуществующий источник).
  Future<bool> ensureHighlightSource() async => false;
}

/// Координатор пересборки оверлеев карты.
///
/// Две задачи прохода MAP-LANG-SWITCH-RACE:
///   * сериализация: teardown и build разных пересборок не пересекаются
///     (раньше снос одной успевал пройти между addSource и addLayer
///     другой — отсюда «source not found» и «cannot be removed»);
///   * поколение: операция, устаревшая после await, не пишет в стиль.
///
/// Teardown НЕ прерывается по поколению: прерванный на середине снос
/// оставляет слои без источников и ломает следующую сборку.
class MapOverlaySync {
  MapOverlaySync(this._editor);

  final MapOverlayEditor _editor;

  int _generation = 0;

  Future<void>? _tail;

  /// Текущее поколение пересборки.
  int get generation => _generation;

  /// Открывает новое поколение: всё запущенное раньше устарело.
  int nextGeneration() => ++_generation;

  /// Устарело ли поколение после await.
  bool isStale(int generation) => generation != _generation;

  /// Выполняет [action] исключающе: параллельные вызовы встают в очередь.
  ///
  /// Ошибка операции уходит её вызывающему, но цепочку не рвёт —
  /// следующая операция всё равно дождётся своей очереди.
  Future<T> runExclusive<T>(Future<T> Function() action) {
    final previous = _tail ?? Future<void>.value();

    final result = previous.then((_) => action());

    _tail = result.then((_) {}, onError: (Object _) {});

    return result;
  }

  /// Снимает слои и источники оверлеев по фактическому состоянию стиля.
  ///
  /// Проходы повторяются, пока в стиле остаются наши слои/источники:
  /// частичный сбой прошлой попытки иначе оставляет «already exists».
  Future<void> teardown() async {
    var layers = (await _editor.getLayerIds()).toSet();

    var sources = (await _editor.getSourceIds()).toSet();

    for (var pass = 0; pass < kMaxTeardownPasses; pass++) {
      final plan = planOverlayTeardown(layers, sources);

      if (plan.isEmpty) {
        return;
      }

      var removed = 0;

      for (final op in plan) {
        if (op.kind == MapStyleOpKind.removeSource) {
          // Перепроверка прямо перед удалением: слой мог остаться в
          // стиле после сбоя предыдущего прохода.
          final live = await _editor.getLayerIds();

          if (!canRemoveOverlaySource(op.id, live.toSet())) {
            continue;
          }

          await _editor.removeSource(op.id);
        } else {
          await _editor.removeLayer(op.id);
        }

        removed++;
      }

      // Ничего не снялось — дальше будет то же самое.
      if (removed == 0) {
        return;
      }

      layers = (await _editor.getLayerIds()).toSet();

      sources = (await _editor.getSourceIds()).toSet();
    }
  }

  /// Готовит источник выделенной точки к добавлению highlight-слоёв.
  Future<bool> prepareHighlightSource() =>
      runExclusive(_editor.ensureHighlightSource);

  /// Готовит источник выделенной точки БЕЗ захвата блокировки.
  ///
  /// Для вызовов изнутри уже захваченной операции (сборка оверлеев
  /// зовёт это из [_addPoisLayer]): вложенный [runExclusive] ждал бы
  /// завершения самой себя — сборка вставала навсегда, и слои
  /// `trail-lines`/`poi-highlight-halo` не появлялись на карте
  /// (TASK MAP-TWO-BUGS: именно поэтому тап по POI падал на
  /// отсутствующем `trail-lines`).
  Future<bool> ensureHighlightSourceUnlocked() =>
      _editor.ensureHighlightSource();
}
