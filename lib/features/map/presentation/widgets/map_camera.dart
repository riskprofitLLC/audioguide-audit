part of 'map_widget.dart';


mixin _MapCameraMixin on _MapLayersMixin {

  /// Стартовая камера: подгонка под границы острова из манифеста
  /// (`mapBounds`), иначе — центр острова (`mapCenter`, zoom 13),
  /// иначе — общий фолбэк.
  ///
  /// Математика подгонки вынесена в `map_camera_fit.dart` и покрыта
  /// юнит-тестом (test/map_camera_fit_test.dart).
  CameraPosition _startCamera(Manifest? manifest, Size size) {
    return startCameraFor(manifest, size);
  }

  /// Камера, подогнанная под маршруты острова (с запасом),
  /// либо камера по границам острова, если данных нет.
  CameraPosition? _fitToData(
    Manifest? manifest,
    List<Trail> trails,
    List<Poi> pois,
    Size size,
  ) {
    return computeFitCamera(
      manifest: manifest,
      trails: trails,
      pois: pois,
      size: size,
      highlightTrailId: widget.highlightTrailId,
      highlightPoiId: widget.highlightPoiId,
    );
  }


  /// Загружает POI и маршруты острова из репозитория.
  ///
  /// Названия точек берутся из БД (`content_meta.title` языка контента):
  /// бундлового и пакового дубля заголовков нет. Языковой пак остаётся
  /// источником аудио/описаний, когда БД недоступна.
  Future<MapDataBundle> _loadPoisAndTrails(String islandId) async {

    final dataRepository =
        ref.read(mapDataRepositoryFamily(islandId));

    var pois = await dataRepository.loadPois();

    var trails = await dataRepository.loadTrails();

    if (ref.read(activePackLocaleProvider) != null) {
      final packPois = await ref.read(packPoisProvider(islandId).future);
      final manifest = await ref.read(activePackProvider.future);
      pois = applyPackToPois(pois, packPois);
      trails = applyPackToTrails(trails, manifest, islandId);
    }

    final db = await ref.read(dbLocationContentProvider(islandId).future);

    if (db != null && !db.isEmpty) {
      pois = applyDbContentToPois(pois, db);
    }

    return (
      pois: pois,
      trails: trails,
      poiLocations: List.filled(pois.length, islandId),
      trailLocations: List.filled(trails.length, islandId),
    );
  }


  /// Загружает POI и маршруты ВСЕХ локаций каталога.
  ///
  /// Используется в режиме [MapWidget.showAllRegions]: карта
  /// показывает объекты всех регионов сразу, группируя
  /// близкие в кластеры при отдалении.
  Future<MapDataBundle> _loadAllPoisAndTrails() async {

    // Ошибка одной локации не должна прятать объекты остальных
    // девяти: раньше Future.wait ронял всю загрузку целиком, и
    // карта «все регионы» оставалась пустой из-за одного битого
    // ассета.
    final results =
        await Future.wait<({
          String locationId,
          List<Poi> pois,
          List<Trail> trails,
        })>(
      kLocationIds.map((locationId) async {
        try {
          final repo = ref.read(
            mapDataRepositoryFamily(locationId),
          );
          var pois = await repo.loadPois();
          var trails = await repo.loadTrails();
          // Языковой пак: аудио/описания (en-режим).
          if (ref.read(activePackLocaleProvider) != null) {
            final packPois = await ref.read(packPoisProvider(locationId).future);
            final manifest = await ref.read(activePackProvider.future);
            pois = applyPackToPois(pois, packPois);
            trails = applyPackToTrails(trails, manifest, locationId);
          }
          // Названия точек — из БД языка контента (дубля в бандле нет).
          final db = await ref.read(dbLocationContentProvider(locationId).future);
          if (db != null && !db.isEmpty) {
            pois = applyDbContentToPois(pois, db);
          }
          return (
            locationId: locationId,
            pois: pois,
            trails: trails,
          );
        } catch (error, stack) {

          AppLogger.warning(
            '[MapWidget] failed to load $locationId: $error\n$stack',
          );

          return (
            locationId: locationId,
            pois: const <Poi>[],
            trails: const <Trail>[],
          );
        }
      }),
    );

    return (
      pois: [for (final r in results) ...r.pois],
      trails: [for (final r in results) ...r.trails],
      poiLocations: [
        for (final r in results)
          for (final _ in r.pois) r.locationId,
      ],
      trailLocations: [
        for (final r in results)
          for (final _ in r.trails) r.locationId,
      ],
    );
  }


  /// Возвращает общий future загрузки данных, создавая его
  /// при первом обращении.
  ///
  /// В режиме «все регионы» первому обращению отдаётся БЫСТРЫЙ
  /// пакет текущей локации: первые маркеры появляются сразу, а
  /// остальные локации догружаются фоном ([_mergeAllRegions]) и
  /// подливаются в источники — раньше все 9 локаций ждались до
  /// первого маркера (P1-3, 6-й проход).
  Future<MapDataBundle> _ensureDataFuture() {

    return _dataSlot.obtain(
      _effectiveIslandKey,

      () async {
        if (_showAllRegions) {
          return _allRegionsBundle ??
              await _loadPoisAndTrails(_effectiveIslandId);
        }

        return _loadPoisAndTrails(_effectiveIslandId);
      },
    );
  }


  /// Предзагружает данные острова и вычисляет камеру,
  /// подогнанную под маршруты, чтобы маршруты при открытии
  /// карты целиком попадали в кадр с запасом.
  Future<void> _ensureFitData(
    String islandId,
    Manifest? manifest,
    Size size,
  ) async {

    // Пока данные этой локации грузятся, повторные вызовы из build
    // (до `_fitReady`) не порождают новых подписок на тот же future.
    if (_fitRequestedForIsland == islandId) {
      return;
    }

    _fitRequestedForIsland = islandId;

    // Подгонке камеры в режиме «все регионы» нужны только объекты
    // ТЕКУЩЕЙ локации: общий слот держит быстрый пакет первой
    // локации (P1-3) — при переключении локации до конца фоновой
    // догрузки фильтр по нему был бы пуст. Читаем локацию
    // напрямую (репозиторий кешируется провайдером).
    final future = _showAllRegions
        ? _loadPoisAndTrails(islandId)
        : _ensureDataFuture();

    try {

      final (:pois, :trails, :poiLocations, :trailLocations) =
          await future;

      if (!mounted || _effectiveIslandId != islandId) {
        return;
      }

      // Категории, встречающиеся на карте, известны ещё до
      // создания карты — сохраняем их заранее, чтобы регистрация
      // иконок в [_maybeAddOverlays] не ждала повторной загрузки
      // данных и шла параллельно с рендером карты. В режиме
      // «все регионы» — по всем загруженным POI сразу.
      _usedIconCategories = {
        for (final poi in pois)
          if (poi.category != null && poi.category!.isNotEmpty)
            poi.category!,
      };

      // Стартовая камера в режиме «все регионы» подгоняется под
      // ТЕКУЩУЮ локацию (как и раньше): объекты других регионов
      // появляются при панорамировании карты.
      final cameraPois = _showAllRegions
          ? _filterByLocation(pois, poiLocations, islandId)
          : pois;
      final cameraTrails = _showAllRegions
          ? _filterByLocation(trails, trailLocations, islandId)
          : trails;

      final camera = _fitToData(
        manifest,
        cameraTrails,
        cameraPois,
        size,
      );

      setState(() {

        _fitCamera = camera;

        _fitReady = true;
      });
    } catch (error) {

      AppLogger.warning(
        '[MapWidget] _ensureFitData failed: $error',
      );

      if (mounted) {

        setState(() {

          _fitCamera = null;

          _fitReady = true;
        });
      }
    }
  }


  /// Подгонка камеры под текущую локацию на ЖИВОЙ карте после смены
  /// региона: без перелёта (instant/moveCamera) — под шторкой.
  Future<void> _fitCameraToCurrentIsland({required bool instant}) async {
    final controller = _readyController;
    final size = _lastLayoutSize;

    if (controller == null || size == null) {
      return;
    }

    final camera = _fitToData(_manifest, _trails, _pois, size);

    if (camera == null) {
      return;
    }

    if (instant || _suppressCameraAnim) {
      _suppressCameraAnim = false;
      await controller.moveCamera(
        CameraUpdate.newLatLngZoom(camera.target, camera.zoom),
      );
    } else {
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(camera.target, camera.zoom),
      );
    }
  }


  /// Оставляет только элементы [items] текущей локации [locationId]
  /// (по параллельному списку [locations]).
  List<T> _filterByLocation<T>(
    List<T> items,
    List<String> locations,
    String locationId,
  ) =>
      filterByLocation(items, locations, locationId);


  /// Применяет выделение маршрута: перекрашивает слой `trail-lines`
  /// и подводит камеру к выбранному маршруту.
  ///
  /// Вызывается при смене [MapWidget.highlightTrailId] на уже
  /// созданной карте. Для первого открытия камера подгоняется
  /// в [_fitToData], а слой рисуется сразу с нужным цветом.
  Future<void> _applyHighlightTrail() async {

    final controller = _readyController;

    if (controller == null || !_overlaysAdded) {

      return;
    }

    await controller.setLayerProperties(
      kMapTrailLinesLayerId,
      _trailLineLayerProperties(),
    );

    final highlightId = widget.highlightTrailId;

    if (highlightId == null || highlightId.isEmpty) {

      return;
    }

    final selected =
        _trails.where((trail) => trail.id == highlightId).toList();

    if (selected.isEmpty) {

      return;
    }

    final bounds = dataBoundsFor(selected, const []);

    if (bounds == null) {

      return;
    }

    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(bounds.south, bounds.west),
          northeast: LatLng(bounds.north, bounds.east),
        ),
        left: 48,
        top: 48,
        right: 48,
        bottom: 48,
      ),
    );
  }


  /// Применяет выделение точки интереса: перекрашивает маркеры,
  /// наполняет ореол/пульс координатами выбранной точки и подводит
  /// к ней камеру.
  ///
  /// Вызывается при смене [MapWidget.highlightPoiId] на уже
  /// созданной карте и сразу после добавления оверлеев. Для
  /// первого открытия камера подводится в [_fitToData], а маркеры
  /// рисуются сразу с нужным цветом.
  Future<void> _applyHighlightPoi() async {

    final controller = _readyController;

    if (controller == null || !_overlaysAdded) {

      return;
    }

    final highlightId = widget.highlightPoiId;

    final poi = _findPoi(highlightId);

    // TASK MAP-LANG-SWITCH-RACE: пересборка оверлеев (смена языка,
    // режима, локации) могла успеть снять слои/источник — тогда каждый
    // из вызовов ниже падает с «layer/source not found».
    await _withStyleSource(
      kMapPoisSourceId,
      () => controller.setLayerProperties(
        kMapPoiBallsLayerId,
        _poiBallLayerProperties(),
      ),
    );

    await _withStyleSource(
      kMapPoisSourceId,
      () => controller.setLayerProperties(
        kMapPoiIconsLayerId,
        _poiIconLayerProperties(),
      ),
    );

    await _withStyleSource(
      kMapHighlightSourceId,
      () => controller.setGeoJsonSource(
        kMapHighlightSourceId,
        _highlightPoiFeatureCollection(poi),
      ),
    );

    _setPulse(poi != null);

    if (poi == null) {

      return;
    }

    // SPA-переход с обычной /map на /map?poi= не пересоздаёт
    // карту: подводим и центр, и зум — иначе камера оставалась
    // на масштабе прежнего режима.
    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(poi.latitude, poi.longitude),
        kMapHighlightPoiZoom,
      ),
    );
  }


  /// Ищет POI по id среди загруженных точек.
  Poi? _findPoi(String? id) {

    return _findPoiWithLocation(id)?.$1;
  }


  /// Включает/выключает пульсацию кольца вокруг выделенного POI.
  void _setPulse(bool running) {

    if (running == _pulseRunning) {

      return;
    }

    if (running &&
        MediaQuery.maybeDisableAnimationsOf(context) == true) {

      // Доступность (B12): Reduce Motion — без живого пульса,
      // но кольцо остаётся статичным: выделение читается и без
      // анимации.
      _pulseRunning = true;

      _pulseController.stop();

      _lastPulseFrame = null;

      if (_route?.isCurrent != false) {
        setLayerPropertiesQuiet(
          kMapHighlightPulseLayerId,
          // A3: без const — poiHighlightColor теперь вычисляется
          // из роли AppColors.signal, а не из строкового литерала.
          CircleLayerProperties(
            circleColor: mapTransparentColor,
            circleRadius: 26,
            circleOpacity: 0.32,
            circleStrokeColor: poiHighlightColor,
            circleStrokeWidth: 3,
          ),
        );
      }

      return;
    }

    _pulseRunning = running;

    if (running) {

      _lastPulseFrame = null;

      _pulseController.repeat();
    } else {

      _pulseController.stop();
    }
  }


  /// Один тик пульса: обновляет радиус и прозрачность кольца.
  ///
  /// Троттлинг ~80 мс, чтобы не слать setCircleLayerProperties
  /// каждый кадр анимации (это платформенный канал, дорого).
  void _onPulseTick() {

    if (!_pulseRunning || !_overlaysAdded) {

      // Слой «poi-highlight-pulse» есть только при готовых
      // оверлеях: во время пересборки (смена режима показа)
      // тик молча пропускаем.
      return;
    }

    // Поверх карты пушнуты детали POI/маршрута: карта не видна,
    // кадры пульса в платформенный канал не отправляем — анимация
    // контроллера продолжает идти, при возврате кольцо живое.
    if (_route?.isCurrent == false) {

      return;
    }

    final now = DateTime.now();

    if (!shouldEmitPulseFrame(_lastPulseFrame, now)) {
      return;
    }

    _lastPulseFrame = now;

    final frame = pulseFrame(_pulseController.value);

    final radius = frame.radius;

    final opacity = frame.opacity;

    setLayerPropertiesQuiet(
      kMapHighlightPulseLayerId,
      CircleLayerProperties(
        circleColor: mapTransparentColor,
        circleRadius: radius,
        circleOpacity: opacity,
        circleStrokeColor: poiHighlightColor,
        circleStrokeWidth: 3,
      ),
    );
  }
}
