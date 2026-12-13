part of 'map_widget.dart';


/// Адаптер контроллера карты к интерфейсу координатора оверлеев.
///
/// Читает состояние стиля и снимает слои/источники; контроллер берётся
/// лениво на каждый вызов — карта могла быть уничтожена посреди
/// пересборки (уход со страницы).
class _ControllerOverlayEditor extends MapOverlayEditor {
  _ControllerOverlayEditor(this._controllerOf);

  final _ControllerGetter _controllerOf;

  @override
  Future<Set<String>> getLayerIds() async {
    final ids = await _controllerOf.call()?.getLayerIds();

    return (ids ?? const <String>[]).cast<String>().toSet();
  }

  @override
  Future<Set<String>> getSourceIds() async {
    final ids = await _controllerOf.call()?.getSourceIds();

    return (ids ?? const <String>[]).toSet();
  }

  @override
  Future<void> removeLayer(String layerId) async {
    final controller = _controllerOf.call();

    if (controller == null) {
      // Карта уже уничтожена — снимать нечего.
      return;
    }

    await controller.removeLayer(layerId);
  }

  @override
  Future<void> removeSource(String sourceId) async {
    final controller = _controllerOf.call();

    if (controller == null) {
      return;
    }

    await controller.removeSource(sourceId);
  }

  @override
  Future<bool> ensureHighlightSource() async {
    final controller = _controllerOf.call();

    if (controller == null) {
      return false;
    }

    if ((await getSourceIds()).contains(kMapHighlightSourceId)) {
      return true;
    }

    try {
      await controller.addGeoJsonSource(
        kMapHighlightSourceId,
        buildHighlightPoiFeatureCollection(null),
      );

      return true;
    } catch (error, stack) {
      AppLogger.warning(
        '[MapWidget] не удалось создать источник выделения: $error',
      );
      mapTraceError('overlays:highlightSource', error, stack);

      return false;
    }
  }
}

/// Геттер текущего контроллера карты для адаптера оверлеев.
typedef _ControllerGetter = MapLibreMapController? Function();


/// Методы добавления оверлеев карты: маркеры POI (шарики, иконки,
/// подписи), линии маршрутов, маркер позиции пользователя и слои
/// выделения точки интереса (ореол + пульс).
///
/// Также отвечает за регистрацию SDF-иконок категорий в стиле
/// карты и за предзагрузку их байтов. Вынесены из `_MapWidgetState`
/// в отдельный файл, чтобы уменьшить размер основного файла карты.
mixin _MapOverlaysMixin on _MapTrackingMixin {

  /// Локация, для которой мягкий переход уже запущен (TASK L):
  /// защита от повторов при быстром переключении чипов.
  String? _softSwitchTarget;

  /// Координатор сноса/сборки оверлеев (TASK MAP-LANG-SWITCH-RACE).
  ///
  /// Сериализует правки стиля: teardown одной пересборки не может
  /// вклиниться между addSource и addLayer другой — именно это давало
  /// «source not found» и «cannot be removed while layer is using it».
  /// Геттер контроллера отдаётся лениво: на момент создания поля карты
  /// ещё нет, а адаптер берёт её на каждый вызов.
  late final overlaySync =
      MapOverlaySync(_ControllerOverlayEditor(() => _controller));

  /// Читает байты всех SDF-иконок категорий POI в [_iconDataCache].
  ///
  /// Выполняется fire-and-forget в [initState]; [_registerPoiIcons]
  /// берёт готовые байты из кеша и регистрирует их в стиле.
  Future<void> _preloadIconBytes() async {
    final entries = [
      for (final entry in _poiIconAssets.entries) entry.value,
      'map-pin.png',
      // Конус курса маркера «Вы здесь» (B1/B3, 18-й проход).
      'user-heading-cone.png',
    ];

    await Future.wait(
      entries.map((file) async {
        if (_iconDataCache.containsKey(file)) {
          return;
        }

        try {
          final data = await rootBundle.load(
            'assets/map_icons/$file',
          );

          _iconDataCache[file] = data;
        } catch (e) {
          AppLogger.warning(
            '[MapWidget] не удалось предзагрузить иконку '
            '$file: $e',
          );
        }
      }),
    );
  }


  /// Добавляет оверлеи, ИСКЛЮЧАЮЩЕ: параллельная пересборка встаёт в
  /// очередь и не вклинивается между addSource и addLayer (TASK
  /// MAP-LANG-SWITCH-RACE — отсюда росли «source not found»).
  Future<void> _maybeAddOverlays() =>
      overlaySync.runExclusive(() => _addOverlaysLocked());

  Future<void> _addOverlaysLocked() async {
    final controller = _controller;

    if (controller == null) {
      return;
    }

    // Канвас появляется только после загрузки стиля. Превью не-
    // интерактивен (тап ловит Flutter-распознаватель в
    // map_preview.dart), поэтому убираем канвас из DOM hit-test:
    // во встроенных браузерах (Orca) перехваченный канвасом клик
    // у правого/нижнего края уезжал по координатам — видимые кнопки
    // и область нажатия не совпадали. Повторные вызовы идемпотентны.
    if (widget.preview) {
      disablePreviewCanvasPointerEvents();
    }

    AppLogger.info(
      '[MapWidget] _maybeAddOverlays: '
      'overlaysAdded=$_overlaysAdded',
    );

    // Если оверлеи уже добавлены, но слои пропали из стиля
    // (maplibre перезагрузил стиль — SPA-переход, ресайз,
    // повторный style.load), пересоздаём их заново. Иначе карта
    // останется без маркеров и маршрутов навсегда.
    if (_overlaysAdded) {

      final ids = await controller.getLayerIds();

      if (ids.contains(kMapPoiBallsLayerId)) {
        return;
      }

      AppLogger.warning(
        '[MapWidget] слои оверлеев пропали из стиля '
        '(${ids.length} слоёв) — пересоздаём',
      );

      _overlaysAdded = false;

      // Источники будут созданы заново — кеш «все регионы»
      // нужно долить повторно.
      _allRegionsApplied = false;

      // Стиль перезагрузился — иконки нужно зарегистрировать
      // заново для нового стиля. Иначе _registerPoiIcons()
      // короткозамкнётся на _iconsRegistered == true и маркеры
      // останутся без иконок.
      _iconsRegistered = false;

      _iconsFuture = null;

      _usedIconCategories = const {};

      // Мог уцелеть не весь набор (частичный сбой прошлой попытки):
      // чистим остатки, чтобы повторное добавление не упёрлось
      // в «already exists». Без блокировки: мы уже внутри неё.
      await _teardownOverlaysUnlocked();
    }

    _overlaysAdded = true;

    try {

      // Регистрируем иконки сразу, параллельно с загрузкой данных:
      // категории уже известны после _ensureFitData, иконки
      // появляются вместе с картой, а не после данных. Если данные
      // ещё не загружены (например, явная камера из deep-link),
      // категории неизвестны — тогда иконки регистрирует
      // _loadOverlays после загрузки данных.
      if (_usedIconCategories.isNotEmpty) {
        // Регистрация иконок fire-and-forget: результат (загрузка байтов
        // в стиль) не нужен здесь — `_loadOverlays` дождётся его сам.
        unawaited(_registerPoiIcons());
      }

      await _loadOverlays();

      // Канвас появляется только после первой отрисовки стиля.
      // Здесь он точно существует — ещё раз убираем контейнер/канвас
      // превью из DOM hit-test (идемпотентно).
      if (widget.preview) {
        disablePreviewCanvasPointerEvents();
      }
    } catch (error, stack) {

      AppLogger.warning(
        '[MapWidget] _loadOverlays failed: $error\n$stack',
      );

      // Частично добавленные источники/слои чистим сразу: повтор
      // addSource/addLayer на уже существующие падал бы «already
      // exists» и оверлеи не восстановились бы уже никогда.
      await _teardownOverlaysUnlocked();

      // Сбрасываем флаг, чтобы следующий onStyleLoaded/повторный
      // вызов попробовал добавить оверлеи снова.
      _overlaysAdded = false;

      _allRegionsApplied = false;
    }
  }



  /// Удаляет источники и слои оверлеев, оставшиеся в стиле.
  ///
  /// Повторное добавление после сбоя посреди `_loadOverlays`
  /// (addSource прошёл, addCircleLayer упал) иначе натыкается на
  /// «already exists» и не может восстановиться. Ошибки чистки
  /// (контроллер уже уничтожается и т.п.) не важны — сам вызов
  /// идёт из обработчика другой ошибки.
  ///
  /// TASK MAP-LANG-SWITCH-RACE: снос ИСКЛЮЧАЮЩИЙ (через
  /// [MapOverlaySync.runExclusive] на стороне вызывающих). Раньше он шёл
  /// через await без сериализации, и параллельная пересборка успевала
  /// между removeLayer и removeSource вернуть слои — maplibre отвечал
  /// «Source pois cannot be removed while layer poi-balls is using it».
  ///
  /// Вызывающие, которые уже держат блокировку ([_addOverlaysLocked]),
  /// зовут этот метод напрямую; внешние — через [_rebuildOverlays].
  Future<void> _teardownOverlaysUnlocked() async {

    // A2 (17-й проход): источник сейчас исчезнет — маркер
    // пользователя снова «не готов»: позиции, пришедшие во
    // время пересборки, больше не пишутся в несуществующий
    // источник (unhandled PlatformException).
    _userMarker.onLayerRemoved();

    final controller = _controller;

    if (controller == null) {
      return;
    }

    try {
      // Порядок и guards — в координаторе: сначала ВСЕ слои, только
      // потом источники, и источник удаляется лишь когда на него не
      // ссылается живой слой.
      await overlaySync.teardown();
    } catch (cleanupError) {

      AppLogger.warning(
        '[MapWidget] overlay cleanup failed: $cleanupError',
      );
    }
  }


  /// Смена РЕГИОНА на живой карте: поверх прежней карты проявляется
  /// непрозрачная «бумажная» шторка (цвет темы), под ней грузится новый
  /// стиль; после onStyleLoaded шторка растворяется, оверлеи сбрасываются,
  /// камера ставится без перелёта. Поколение [ _regionSwitchGen ]: при
  /// быстрых тапах A→B→C устаревшая операция не трогает камеру/шторку.
  void _beginRegionSwitch(String nextIsland) {
    final gen = regionSwitchGen.next();

    AppLogger.info(
      '[MapWidget] region switch -> $nextIsland (gen=$gen), veil on',
    );

    _regionSwitching = true;
    _veilOn = true;
    _styleFailed = false;
    _suppressCameraAnim = true;

    _styleTimeout?.cancel();
    _styleTimeout = Timer(const Duration(seconds: 4), () {
      if (mounted && regionSwitchGen.isCurrent(gen) && _regionSwitching) {
        // Стиль так и не пришёл — шторка уступает ErrorState с повтором.
        AppLogger.warning(
          '[MapWidget] region switch gen=$gen: style timeout 4s',
        );
        _styleFailed = true;
        _veilOn = false;
        _regionSwitching = false;
        if (mounted) setState(() {});
      }
    });

    if (mounted) setState(() {});
  }

  /// Завершение смены региона: стиль загрузился (onStyleLoaded) —
  /// шторка растворяется, оверлеи сбрасываются под новую локацию.
  /// Поколение [gen]: устаревший колбэк (быстрые тапы A→B→C) не снимает
  /// шторку — это делает колбэк актуального поколения.
  void _finishRegionSwitch(int gen) {
    if (!_regionSwitching || !regionSwitchGen.isCurrent(gen)) return;

    AppLogger.info('[MapWidget] region switch done, veil off');

    _regionSwitching = false;
    _veilOn = false;
    _styleTimeout?.cancel();

    if (mounted) setState(() {});
  }

  /// TASK L: мягкая смена локации на ЖИВОЙ карте.
  ///
  /// Полный сброс оверлеев уводил build в лоадер — платформенная
  /// вьюха пересобиралась, стиль грузился заново, POI/маршруты
  /// мигали, камера прыгала. Здесь данные источника обновляются
  /// НА МЕСТЕ (слои не удаляются), камера доезжает анимацией.
  Future<void> _softSwitchIsland(String islandId) async {
    if (_softSwitchTarget == islandId) {
      return;
    }

    _softSwitchTarget = islandId;

    // Поколение: быстрые тапы A→B→C — устаревшая операция после await
    // не трогает источники и камеру (побеждает последний тап).
    final gen = regionSwitchGen.current;

    AppLogger.info('[MapWidget] soft island switch -> $islandId');

    // Камеру пересчитываем под новую локацию (плавный подлёт ниже).
    _fitReady = false;

    _fitRequestedForIsland = null;

    try {
      final bundle = await _ensureDataFuture();

      if (!mounted || _effectiveIslandId != islandId || !regionSwitchGen.isCurrent(gen)) {
        return;
      }

      // Иконки категорий новой локации: без сброса флагов
      // короткое замыкание _registerPoiIcons пропустит новые.
      _usedIconCategories = {
        for (final poi in bundle.pois)
          if (poi.category != null && poi.category!.isNotEmpty)
            poi.category!,
      };

      _iconsRegistered = false;

      _iconsFuture = null;

      await _registerPoiIcons();

      if (!mounted || _effectiveIslandId != islandId || !regionSwitchGen.isCurrent(gen)) {
        return;
      }

      final controller = _readyController;

      if (controller == null || !_overlaysAdded) {
        // Карта не готова — обычный путь добьётся при style.load.
        return;
      }

      // Данные источника обновляем на месте: слои живы, маркеры не мигают.
      // TASK MAP-LANG-ICONS: запись ИСКЛЮЧАЮЩАЯ (иначе она могла вклиниться
      // между сносом и сборкой оверлеев), а учёт применённого пакета
      // «все регионы» сбрасывается — иначе догрузка всех локаций после
      // мягкого переключения считалась бы уже сделанной.
      await overlaySync.runExclusive(() async {
        if (!mounted ||
            _effectiveIslandId != islandId ||
            !regionSwitchGen.isCurrent(gen)) {
          return;
        }

        final liveController = _readyController;

        if (liveController == null || !_overlaysAdded) {
          return;
        }

        final filtered = filterPoisByCategory(
          bundle.pois,
          bundle.poiLocations,
          _activeCategoryFilter,
        );

        await liveController.setGeoJsonSource(
          kMapPoisSourceId,
          _poiFeatureCollection(
            filtered.pois,
            filtered.locations,
            namespaced: _showAllRegions,
            favoriteKeys: _currentFavoriteKeys(),
            listenedKeys: _currentListenedKeys(),
          ),
        );

        await liveController.setGeoJsonSource(
          kMapTrailsSourceId,
          _trailFeatureCollection(
            bundle.trails,
            bundle.trailLocations,
            namespaced: _showAllRegions,
          ),
        );

        _invalidateAllRegionsApplied();
      });

      // Мягкий переход подлил в источник только свою локацию — полный
      // пакет «все регионы» возвращаем догрузкой (TASK MAP-LANG-ICONS).
      if (_showAllRegions) {
        unawaited(_mergeAllRegions());
      }

      _pois = bundle.pois;

      _trails = bundle.trails;

      _poiLocations = bundle.poiLocations;

      _trailLocations = bundle.trailLocations;

      _appliedFavoriteKeys = _currentFavoriteKeys();

      _appliedListenedKeys = _currentListenedKeys();

      // Камера — плавно к границам новой локации (живая карта
      // игнорирует initialCameraPosition).
      final size = _lastLayoutSize;

      if (size != null) {
        final camera =
            _fitToData(_manifest, bundle.trails, bundle.pois, size);

        if (camera != null) {
          await controller.animateCamera(
            CameraUpdate.newLatLngZoom(camera.target, camera.zoom),
          );
        }
      }
    } catch (error, stack) {
      // Сбрасываем цель: после сбоя повторный переход на ту же
      // локацию не должен пропускаться (замечание Sonnet, п.2.3).
      _softSwitchTarget = null;

      AppLogger.warning(
        '[MapWidget] soft island switch failed: $error\n$stack',
      );
    }
  }

  Future<void> _loadOverlays() async {
    final islandId = _effectiveIslandId;

    // AU-X5: метка входа в построение оверлеев (только при трассировке).
    mapTraceStep('overlays:enter islandId=$islandId');

    AppLogger.info(
      '[MapWidget] _loadOverlays start islandId=$islandId',
    );

    final future = _ensureDataFuture();

    final (:pois, :trails, :poiLocations, :trailLocations) = await future;

    AppLogger.infoFn(
      () => '[MapWidget] _loadOverlays loaded islandId=$islandId '
          'pois=${pois.length} trails=${trails.length} '
          'showAllRegions=$_showAllRegions '
          'trailNames=${trails.map((t) => t.name).toList()}',
    );

    if (!mounted || _effectiveIslandId != islandId) {
      return;
    }

    // Регистрируем только иконки категорий, которые реально
    // встречаются на карте (+ дефолтную). В режиме «все регионы»
    // берём категории всех загруженных POI. На web каждый
    // addImage — платформенный roundtrip, лишние вызовы
    // задерживают появление маркеров.
    _usedIconCategories = {
      for (final poi in pois)
        if (poi.category != null && poi.category!.isNotEmpty)
          poi.category!,
    };

    final iconsFuture = _registerPoiIcons();

    await iconsFuture;

    if (!mounted || _effectiveIslandId != islandId) {
      return;
    }

    _pois = pois;

    _trails = trails;

    _poiLocations = poiLocations;

    _trailLocations = trailLocations;

    await _addPoisLayer(pois, poiLocations);

    // Источник `pois` уже собран с актуальными ключами избранного
    // и прослушанных (в _addPoisLayer), поэтому отмечаем их как
    // применённые, чтобы следующий запрос на пересборку был no-op.
    _appliedFavoriteKeys = _currentFavoriteKeys();

    _appliedListenedKeys = _currentListenedKeys();

    _appliedCategoryFilter = _activeCategoryFilter;

    await _addTrailsLayer(trails, trailLocations);

    if (!widget.preview) {
      await _addUserPositionLayer();
    }

    await _addPoiHighlightLayer();

    await _applyHighlightPoi();

    if (kDebugMode) {
      try {
        final ids = await _controller?.getLayerIds() ?? const [];
        final sources = await _controller?.getSourceIds() ?? const [];
        AppLogger.info('[MapWidget] DEBUG layers=${ids.length} $ids');
        AppLogger.info('[MapWidget] DEBUG sources=$sources');
        final visible = await _controller?.getVisibleRegion();
        AppLogger.info('[MapWidget] DEBUG visible=$visible');
      } catch (e) {
        AppLogger.info('[MapWidget] DEBUG error $e');
      }
    }

    AppLogger.info(
      '[MapWidget] _loadOverlays done for $islandId',
    );

    // Первые маркеры уже на карте: в режиме «все регионы»
    // догружаем остальные локации фоном и подливаем их в
    // источники (P1-3, 6-й проход).
    if (_showAllRegions) {
      unawaited(_mergeAllRegions());
    }
  }

  /// Сбрасывает учёт применённого пакета «все регионы».
  ///
  /// TASK MAP-LANG-ICONS: любой писатель источника `pois`/`trails` кроме
  /// [_applyAllRegionsBundle] обязан звать это — иначе после его записи
  /// учёт продолжает утверждать, что полный пакет в источнике, и
  /// догрузка всех локаций больше не повторяется (значки точек вне
  /// текущей локации пропадают навсегда).
  void _invalidateAllRegionsApplied() {
    _allRegionsApplied = false;

    _allRegionsLang = null;
  }

  /// Фоновая догрузка остальных локаций каталога в режиме «все
  /// регионы» (P1-3, 6-й проход).
  ///
  /// Первые маркеры рисуются по быстрому пакету текущей локации
  /// (см. [_ensureDataFuture]); полный пакет (9 локаций, сидинг
  /// + парсинг poi.json до 122 КБ) грузится здесь и подливается
  /// в ИМЕЮЩИЕСЯ источники `pois`/`trails` через setGeoJsonSource
  /// — кластеры пересчитываются, слои не пересоздаются.
  /// Идемпотентен; завершившаяся догрузка кешируется в
  /// [_allRegionsBundle].
  ///
  /// Кеш НЕ является признаком «уже в источнике»: после сброса
  /// оверлеев источник пересоздаётся быстрым пакетом локации, и
  /// кеш нужно подлить заново — иначе на карте остаются объекты
  /// одной локации (пустая «все регионы» после ухода с ?poi=).
  ///
  /// TASK MAP-LANG-ICONS: просьба не теряется, а результат чужого языка
  /// не применяется. Раньше вторая просьба (смена языка контента, пока
  /// идёт догрузка) уходила в ранний return — новая догрузка никем не
  /// запускалась, карта оставались с ОДНОЙ локацией, и все значки точек
  /// вне её пропадали. Теперь такая просьба запоминается и повторяется
  /// по завершении текущей; загрузка, начатая до смены языка, свой
  /// результат не применяет и не кеширует.
  Future<void> _mergeAllRegions() async {
    if (_allRegionsMergeInFlight) {
      // Просьба пришла, пока другая догрузка в полёте: не теряем её.
      _allRegionsMergePending = true;

      return;
    }

    // Пакет уже загружен и применён для ТЕКУЩЕГО языка — делать нечего.
    if (_allRegionsApplied &&
        allRegionsCacheUsable(
          hasBundle: _allRegionsBundle != null,
          bundleLang: _allRegionsLang,
          currentLang: _contentLang,
        )) {
      return;
    }

    _allRegionsMergeInFlight = true;

    try {
      do {
        _allRegionsMergePending = false;

        // Язык на момент старта: названия точек живут в БД выбранного
        // языка, поэтому пакет чужого языка не применяем и не кешируем.
        final langAtStart = _contentLang;

        final cached = allRegionsCacheUsable(
          hasBundle: _allRegionsBundle != null,
          bundleLang: _allRegionsLang,
          currentLang: langAtStart,
        )
            ? _allRegionsBundle
            : null;

        final bundle =
            cached ?? await _loadAllPoisAndTrails();

        if (!shouldApplyAllRegionsBundle(
          mounted: mounted,
          showAllRegions: _showAllRegions,
          langAtStart: langAtStart,
          currentLang: _contentLang,
        )) {
          continue;
        }

        _allRegionsBundle = bundle;

        _allRegionsLang = langAtStart;

        await _applyAllRegionsBundle(bundle);
      } while (_allRegionsMergePending);
    } catch (error, stack) {
      AppLogger.warning(
        '[MapWidget] _mergeAllRegions failed: $error\n$stack',
      );
    } finally {
      _allRegionsMergeInFlight = false;

      _allRegionsMergePending = false;
    }
  }

  /// Доливает готовый пакет «все регионы» в текущие источники
  /// `pois`/`trails` (setGeoJsonSource — слои и кластеры не
  /// пересоздаются). Вынесено из [_mergeAllRegions], чтобы кеш
  /// можно было применить и повторно — после пересборки оверлеев.
  Future<void> _applyAllRegionsBundle(MapDataBundle bundle) async {
    try {
      final controller = _controller;

      if (controller == null || !_overlaysAdded) {
        return;
      }

      // Иконки новых категорий: регистратор короткозамкнут
      // флагом _iconsRegistered — сбрасываем и перерегистрируем
      // (добавление существующего имени ловится внутри).
      final mergedCategories = {
        for (final poi in bundle.pois)
          if (poi.category != null && poi.category!.isNotEmpty)
            poi.category!,
      };

      if (!mergedCategories.every(_usedIconCategories.contains)) {
        _usedIconCategories = mergedCategories;

        _iconsRegistered = false;

        _iconsFuture = null;

        await _registerPoiIcons();
      }

      if (!mounted) {
        return;
      }

      _pois = bundle.pois;

      _trails = bundle.trails;

      _poiLocations = bundle.poiLocations;

      _trailLocations = bundle.trailLocations;

      final keys = _currentFavoriteKeys();

      final listenedKeys = _currentListenedKeys();

      // Фильтр категорий (1c) действует и в режиме «все регионы».
      final filtered = filterPoisByCategory(
        bundle.pois,
        bundle.poiLocations,
        _activeCategoryFilter,
      );

      // Правка считается применённой, только если ДОШЛА до стиля:
      // посреди пересборки оверлеев источник мог быть снят, и
      // молчаливый пропуск оставлял карту с одной локацией навсегда
      // (TASK MAP-LANG-ICONS).
      final poisLanded = await _withStyleSource(
        kMapPoisSourceId,
        () => controller.setGeoJsonSource(
          kMapPoisSourceId,
          _poiFeatureCollection(
            filtered.pois,
            filtered.locations,
            namespaced: true,
            favoriteKeys: keys,
            listenedKeys: listenedKeys,
          ),
        ),
      );

      final trailsLanded = await _withStyleSource(
        kMapTrailsSourceId,
        () => controller.setGeoJsonSource(
          kMapTrailsSourceId,
          _trailFeatureCollection(
            bundle.trails,
            bundle.trailLocations,
            namespaced: true,
          ),
        ),
      );

      if (!poisLanded || !trailsLanded) {
        return;
      }

      _appliedFavoriteKeys = keys;

      _appliedListenedKeys = listenedKeys;

      _appliedCategoryFilter = _activeCategoryFilter;

      // Пакет в источнике: повторное применение не нужно, пока
      // оверлеи не пересобраны.
      _allRegionsApplied = true;

      AppLogger.infoFn(
        () => '[MapWidget] _applyAllRegionsBundle done: '
            'pois=${bundle.pois.length} trails=${bundle.trails.length}',
      );
    } catch (error, stack) {
      AppLogger.warning(
        '[MapWidget] _applyAllRegionsBundle failed: $error\n$stack',
      );
    }
  }


  /// Маркер «Вы здесь» (B1, 17-й проход): классический синий
  /// «гугл-точки» — роль [AppColors.mapUser]. От маркеров POI
  /// (#1668A8, шарик с иконкой) отличается конструкцией: белое
  /// кольцо, круг точности и стрелка курса при движении.
  final String _mapUserColor = AppColors.mapHex(AppColors.mapUser);

  /// Белое кольцо вокруг точки пользователя (B1): роль
  /// [AppColors.onScrim] вместо литерала — цвет живёт в одном месте
  /// с палитрой (V3 audit-code2).
  final String _mapUserRingColor = AppColors.mapHex(AppColors.onScrim);

  /// Радиус круга точности (метры → пиксели) — чистая функция
  /// в map_layer_expressions.dart (buildAccuracyRadiusExpression).

  /// Добавляет на карту маркер текущей позиции пользователя.
  ///
  /// Слои снизу вверх (B1, 17-й проход; 18-й — свежесть/конус/
  /// окантовка):
  /// - `user-position-accuracy` — полупрозрачный круг точности
  ///   с белой окантовкой (B6), только у СВЕЖЕГО фикса с accuracy
  ///   (радиус в метрах → пиксели zoom-выражением, MapLibre
  ///   считает тригонометрию в РАДИАНАХ, минимум 16 px);
  /// - `user-position-dot` — залитая точка с белым кольцом 3 px;
  ///   у давнего фикса приглушена (свойство `fresh`, B1);
  /// - `user-position-heading` — конус направления ПОД точкой
  ///   (виден только при движении и свежем курсе, B3). belowLayerId
  ///   обязан ссылаться на УЖЕ добавленный слой — точка строится
  ///   первой (иначе maplibre роняет стиль «before non-existing
  ///   layer» — поймано веб-пробой).
  ///
  /// A1: сразу после добавления восстанавливает последнюю
  /// позицию (свою или сервиса) — при `distanceFilter: 10`
  /// стоящий пользователь не получил бы маркер до сдвига.
  /// B1 (18-й): живых фиксов не было — показываем последний фикс
  /// ПЛАТФОРМЫ приглушённым маркером (датчик ОС хранит его без
  /// активной подписки; web — не хранит).
  Future<void> _addUserPositionLayer() async {

    final controller = _controller;

    if (controller == null) {
      return;
    }

    await controller.addGeoJsonSource(
      UserMarkerSource.sourceId,
      UserMarkerSource.featureCollection(null),
    );

    // Круг точности: только у СВЕЖЕГО фикса с известной accuracy
    // (A7: null-ключи больше не пишутся — фильтр надёжен на web).
    // B6: белая окантовка — радиус читается и на воде, и на суше.
    await controller.addCircleLayer(
      UserMarkerSource.sourceId,
      kMapUserAccuracyLayerId,
      CircleLayerProperties(
        circleColor: _mapUserColor,
        circleOpacity: 0.14,
        circleRadius: buildAccuracyRadiusExpression(),
        circleStrokeColor: _mapUserRingColor,
        circleStrokeWidth: 1.5,
        circleStrokeOpacity: 0.55,
      ),
      filter: [
        'all',
        ['has', 'accuracy'],
        ['==', ['get', 'fresh'], true],
      ],
    );

    // Точка: у давнего фикса — приглушённая (B1), круг точности
    // на ней уже скрыт фильтром свежести.
    await controller.addCircleLayer(
      UserMarkerSource.sourceId,
      kMapUserDotLayerId,
      // A3: без const — _mapUserColor из роли AppColors.mapUser.
      CircleLayerProperties(
        circleColor: _mapUserColor,
        circleRadius: 7,
        circleOpacity: [
          'case',
          ['==', ['get', 'fresh'], true],
          1.0,
          0.45,
        ],
        circleStrokeColor: _mapUserRingColor,
        // Белое кольцо 3 px (B1) — отделяет точку от фона карты
        // и от маркеров ПОИ.
        circleStrokeWidth: 3,
      ),
    );

    // Конус направления при движении (B3, 18-й проход):
    // полупрозрачный сектор ПОД точкой, поворачивается свойством
    // heading; виден только у свежего фикса при движении быстрее
    // ~1 м/с. НЕ SDF — цвет фиксированный (белый кант + морской
    // синий в PNG).
    try {

      final bytes = _iconDataCache['user-heading-cone.png'] ??
          await rootBundle.load(
            'assets/map_icons/user-heading-cone.png',
          );

      _iconDataCache['user-heading-cone.png'] = bytes;

      await controller.addImage(
        'user-heading-cone',
        bytes.buffer.asUint8List(),
        false,
      );

    } catch (error, stack) {

      AppLogger.warning(
        '[MapWidget] не удалось зарегистрировать конус курса: $error',
      );
      mapTraceError('overlays:headingCone', error, stack);
    }

    await controller.addSymbolLayer(
      UserMarkerSource.sourceId,
      kMapUserHeadingLayerId,
      const SymbolLayerProperties(
        iconImage: 'user-heading-cone',
        iconRotate: ['get', 'heading'],
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        iconSize: 1.35,
      ),
      // A7: фильтр требует СУЩЕСТВОВАНИЕ ключей — null-свойства
      // больше не пишутся, сравнения с null не выполняются вовсе.
      filter: [
        'all',
        ['==', ['get', 'fresh'], true],
        ['has', 'heading'],
        ['has', 'speed'],
        ['>', ['get', 'speed'], 1.0],
      ],
      belowLayerId: kMapUserDotLayerId,
    );

    _userMarker.onLayerAdded();

    // A1: пересборка оверлеев не должна прятать стоящего
    // пользователя — восстанавливаем последнюю позицию сразу,
    // без ожидания GPS-тика.
    final location = ref.read(locationServiceProvider);

    var fallback = location.lastKnownPosition;

    var fallbackFresh = true;

    // B1: живых фиксов не было — давний фикс датчика ОС, он
    // рисуется приглушённым (первый настоящий приедет сам).
    if (fallback == null && !kIsWeb) {

      fallback = await location.platformLastKnownPosition();

      fallbackFresh = false;
    }

    await _userMarker.restoreInto(
      _MapLibreUserMarkerSink(controller),
      fallback: fallback,
      fallbackFresh: fallbackFresh,
    );
  }

  Future<void> _addPoisLayer(
    List<Poi> pois,
    List<String> poiLocations,
  ) async {

    final controller = _controller;

    if (controller == null) {
      return;
    }

    final filtered = filterPoisByCategory(
      pois,
      poiLocations,
      _activeCategoryFilter,
    );

    final featureCollection = _poiFeatureCollection(
      filtered.pois,
      filtered.locations,
      namespaced: _showAllRegions,
      favoriteKeys: _currentFavoriteKeys(),
      listenedKeys: _currentListenedKeys(),
    );

    // Кластеризация нужна на любой ПОЛНОЙ карте (в т.ч. с подсветкой
    // ?poi=/?trail=): при отдалении близкие точки группируются в
    // кластеры с числом, тап по кластеру приближает карту — группа
    // распадается. Только превью без кластеров: мини-карта маленькая,
    // кластер (радиус 50 px) съел бы все точки острова целиком.
    final useClusters = !widget.preview;

    if (useClusters) {

      // Источник создаём через addSource с кластеризацией: maplibre
      // сам группирует близкие точки в кластеры (свойства
      // `point_count`) при отдалении и распаковывает их при
      // приближении.
      await controller.addSource(
        kMapPoisSourceId,
        GeojsonSourceProperties(
          data: featureCollection,
          cluster: true,
          // Радиус поиска соседей в пикселях.
          clusterRadius: 50,
          // Выше этого zoom кластеры не создаются — точки рисуются
          // по одной (на уровне отдельного региона/острова).
          clusterMaxZoom: 14,
        ),
      );

    } else {

      await controller.addGeoJsonSource(
        kMapPoisSourceId,
        featureCollection,
      );
    }

    await controller.addGeoJsonSource(
      kMapHighlightSourceId,
      _highlightPoiFeatureCollection(null),
    );

    await _registerPoiIcons();

    // Кластерные кружки с количеством объектов — на любой полной
    // карте (создавались только в режиме «все регионы» — на карте с
    // подсветкой ?poi= группировки не было). Кластеры и единичные
    // POI взаимоисключаются по фильтрам `has point_count`.
    if (useClusters) {

      await controller.addCircleLayer(
        kMapPoisSourceId,
        kMapPoisClustersLayerId,
        _poiClusterLayerProperties(),
        filter: ['has', 'point_count'],
      );

      await controller.addSymbolLayer(
        kMapPoisSourceId,
        kMapPoisClusterCountLayerId,
        _poiClusterCountProperties(),
        filter: ['has', 'point_count'],
      );
    }

    // Фильтр «не кластер» применяется только к кластеризованному
    // источнику: на превью у точки нет `point_count`, и фильтр
    // не нужен (по лишней надёжности — maplibre допускает).
    final unclusteredFilter = ['!', ['has', 'point_count']];

    // Цветной шарик-подложка под иконкой.
    await controller.addCircleLayer(
      kMapPoisSourceId,
      kMapPoiBallsLayerId,
      _poiBallLayerProperties(),
      filter: useClusters ? unclusteredFilter : null,
    );

    // Золотой ободок вокруг избранных POI — поверх шарика, под
    // иконкой. Слой привязан к тому же источнику `pois`, поэтому
    // ободки прячутся вместе с точками, собранными в кластер
    // (фильтр «не кластер").
    await controller.addCircleLayer(
      kMapPoisSourceId,
      kMapPoiFavoriteRingLayerId,
      _poiFavoriteRingLayerProperties(),
      filter: useClusters
          ? [
              'all',
              unclusteredFilter,
              ['==', ['get', 'isFavorite'], true],
            ]
          : ['==', ['get', 'isFavorite'], true],
    );

    await controller.addSymbolLayer(
      kMapPoisSourceId,
      kMapPoiIconsLayerId,
      _poiIconLayerProperties(),
      filter: useClusters ? unclusteredFilter : null,
    );

    // Подписи достопримечательностей над маркерами.
    //
    // Появляются с zoom 10, чтобы были видны сразу при открытии
    // карты острова (стартовая камера ~zoom 10-11). В режиме
    // превью подписи не рисуются — мини-карта слишком маленькая.
    if (!widget.preview) {

      await controller.addSymbolLayer(
        kMapPoisSourceId,
        kMapPoiLabelsLayerId,
        SymbolLayerProperties(
          // Подпись точки: «1. Вход — продажа билетов возле моря».
          // Строка собирается в `_poiFeatureCollection` (поле `label`):
          // номер подставляется, только если он задан (для точек
          // острова Гемилер нумерация явная из poi.json, для остальных
          // островов — порядок следования; точки без номера — просто
          // название без префикса).
          textField: [Expressions.get, 'label'],
          textFont: ['NotoSans'],
          // Подписи масштабируются вместе с картой: при отдалении
          // текст уменьшается, при приближении — заметно растёт
          // (в 2 раза от zoom 9 до zoom 21, как и иконки).
          textSize: _poiLabelTextSize(),
          textMaxWidth: 10,
          textLineHeight: 1.15,
          // Подписи «подвижные»: движок сам выбирает, с какой стороны
          // точки поставить текст (top/bottom/left/right/углы), чтобы
          // не наезжать на соседние подписи. textAnchor/textOffset в
          // этом режиме игнорируются — вместо них радиальный отступ.
          textVariableAnchor: const [
            'top',
            'bottom',
            'left',
            'right',
            'top-left',
            'top-right',
            'bottom-left',
            'bottom-right',
          ],
          textRadialOffset: 1.0,
          // A2: цвета подписи берутся из палитры карты — раньше
          // здесь были хардкодом строки, и в тёмной теме чернильный
          // текст с белым гало выглядел чужеродно.
          textColor: _mapStyleColors.poiLabelColor,
          // Тонкая обводка для читаемости поверх карты, без
          // размытия: широкий halo (width 2.0 + blur 1.2) выглядел
          // как растушёванный фон и «съедал» чёткость букв.
          textHaloColor: _mapStyleColors.poiLabelHaloColor,
          textHaloWidth: 1.0,
          textHaloBlur: 0.0,
          // Подписи НЕ должны накладываться друг на друга: движок
          // разрешает коллизии, раздвигая подписи по свободным
          // сторонам (textVariableAnchor выше). Если подпись некуда
          // поставить без наложения — она прячется, а не пишется
          // поверх другой (раньше textAllowOverlap: true давал
          // нечитаемую кашу на тесных точках Гемилера 6-8).
          textAllowOverlap: false,
        ),
        minzoom: 10,
        filter: [
          'all',
          ['has', 'title'],
          ['!', ['has', 'point_count']],
        ],
      );
    }

    // Статичный ореол вокруг выделенной точки — под маркером.
    //
    // TASK MAP-LANG-SWITCH-RACE: источник мог исчезнуть между
    // addGeoJsonSource выше и этим вызовом (параллельный снос) —
    // тогда addLayer падает с «source poi-highlight not found».
    // TASK MAP-TWO-BUGS: БЕЗ захвата блокировки — сборка оверлеев
    // уже идёт внутри runExclusive, вложенный захват ждал бы сам
    // себя и до строки с trail-lines дело не доходило.
    if (!await overlaySync.ensureHighlightSourceUnlocked()) {
      AppLogger.warning(
        '[MapWidget] источник выделения недоступен — ореол не добавлен',
      );

      return;
    }

    await controller.addCircleLayer(
      kMapHighlightSourceId,
      kMapHighlightHaloLayerId,
      // A3: без const — цвет из роли AppColors.signal.
      CircleLayerProperties(
        circleColor: poiHighlightColor,
        circleRadius: 22,
        circleOpacity: 0.2,
      ),
      belowLayerId: kMapPoiIconsLayerId,
    );
  }


/// Регистрирует SDF-иконки категорий POI в стиле карты.
  ///
  /// Иконки — белые силуэты из `assets/map_icons/` (Font Awesome);
  /// при рендере перекрашиваются через `iconColor` и получают
  /// белую обводку через `iconHaloColor`. SDF-режим позволяет
  /// перекрашивать иконку без генерации набора цветных PNG.
  ///
  /// Повторные вызовы (из [_loadOverlays] и [_addPoisLayer]) ждут
  /// один и тот же future, поэтому слои `poi-balls`/`poi-icons`
  /// добавляются только после реальной регистрации всех иконок —
  /// маркеры появляются сразу с картой, без «всплывания».
  Future<void> _registerPoiIcons() {
    if (_iconsRegistered) {
      return Future.value();
    }

    return _iconsFuture ??= _registerPoiIconsOnce();
  }

  Future<void> _registerPoiIconsOnce() async {
    final controller = _controller;

    if (controller == null) {
      // Контроллер ещё не создан — не помечаем иконки
      // зарегистрированными и не кешируем no-op future:
      // позже, когда карта появится, [_registerPoiIcons]
      // вызовется снова и зарегистрирует их.
      _iconsFuture = null;

      return;
    }

    final entries = [
      for (final entry in _poiIconAssets.entries)
        if (_usedIconCategories.contains(entry.key))
          (name: 'poi-${entry.key}', file: entry.value),
      (name: _poiDefaultIconName, file: 'map-pin.png'),
    ];

    // Читаем ВСЕ файлы иконок параллельно, из кеша, если уже читали.
    final loaded = await Future.wait(
      entries.map((entry) async {
        try {
          final data = _iconDataCache[entry.file] ??
              await rootBundle.load('assets/map_icons/${entry.file}');

          _iconDataCache[entry.file] = data;

          return (
            name: entry.name,
            bytes: data.buffer.asUint8List(),
          );
        } catch (e) {
          AppLogger.warning(
            '[MapWidget] не удалось загрузить иконку '
            '${entry.name}: $e',
          );

          return null;
        }
      }),
    );

    // Регистрируем все иконки в стиле параллельно.
    await Future.wait(
      loaded.whereType<({String name, Uint8List bytes})>()
          .map((result) async {
        try {
          await controller.addImage(
            result.name,
            result.bytes,
            true,
          );
        } catch (e) {
          AppLogger.warning(
            '[MapWidget] не удалось зарегистрировать '
            'иконку ${result.name}: $e',
          );
        }
      }),
    );

    _iconsRegistered = true;
  }


  /// Добавляет пульсирующее кольцо вокруг выделенной точки.
  ///
  /// Слой-кольцо (прозрачная заливка, только обводка) добавляется
  /// ПОСЛЕ маркеров и маршрутов, поэтому рисуется поверх них, но
  /// не перекрывает сам маркер. Анимация — в [_onPulseTick].
  Future<void> _addPoiHighlightLayer() async {

    final controller = _controller;

    if (controller == null) {
      return;
    }

    // TASK MAP-LANG-SWITCH-RACE: без источника `poi-highlight` валидация
    // maplibre отвергает слой («source not found»). Источник создаём при
    // необходимость, а не надеемся на порядок прошлой сборки.
    // TASK MAP-TWO-BUGS: тоже без захвата блокировки (см. _addPoisLayer).
    if (!await overlaySync.ensureHighlightSourceUnlocked()) {
      AppLogger.warning(
        '[MapWidget] источник выделения недоступен — пульс не добавлен',
      );

      return;
    }

    await controller.addCircleLayer(
      kMapHighlightSourceId,
      kMapHighlightPulseLayerId,
      // A3: без const — цвет из роли AppColors.signal.
      CircleLayerProperties(
        circleColor: mapTransparentColor,
        circleRadius: 14,
        circleOpacity: 0.6,
        circleStrokeColor: poiHighlightColor,
        circleStrokeWidth: 3,
      ),
    );
  }


  /// Переприменяет избранное к источнику `pois`.
  ///
  /// Пересобирает GeoJSON источник с обновлённым свойством
  /// `isFavorite`, из-за чего сигнальная заливка/ободок избранных
  /// POI появляются/пропадают на уже построенной карте (в том
  /// числе при переключении звезды в информационном шите).
  ///
  /// Вызывается после смены [favoritesControllerProvider]. Сравнение
  /// с [_appliedFavoriteKeys] делает метод дешёвым no-op, когда
  /// избранное не менялось (например, при перестройках виджета).
  Future<void> _applyFavoriteStates() async {

    final controller = _readyController;

    if (controller == null || !_overlaysAdded || _pois.isEmpty) {
      return;
    }

    final keys = _currentFavoriteKeys();

    final listenedKeys = _currentListenedKeys();

    // Мемоизация по ОБЕИМ наборам: пересборка — только когда
    // изменился хотя бы один (1b: прослушанные вместе с избранными).
    final favoritesSame = keys.length == (_appliedFavoriteKeys?.length ?? -1) &&
        keys.containsAll(_appliedFavoriteKeys ?? const {});
    final listenedSame =
        listenedKeys.length == (_appliedListenedKeys?.length ?? -1) &&
            listenedKeys.containsAll(_appliedListenedKeys ?? const {});
    final filterSame = _appliedCategoryFilter == _activeCategoryFilter;

    if (favoritesSame && listenedSame && filterSame) {
      return;
    }

    AppLogger.info(
      '[MapWidget] _applyFavoriteStates: '
      'favoritesChanged=${keys.length} listenedChanged=${listenedKeys.length}',
    );

    // Фильтр категорий (1c): применяется при каждой сборке
    // источника; мемоизация учитывает его тоже.
    final filtered = filterPoisByCategory(
      _pois,
      _poiLocations,
      _activeCategoryFilter,
    );

    final featureCollection = _poiFeatureCollection(
      filtered.pois,
      filtered.locations,
      namespaced: _showAllRegions,
      favoriteKeys: keys,
      listenedKeys: listenedKeys,
    );

    // TASK MAP-LANG-ICONS: перекраска избранного — тоже запись источника
    // `pois`, поэтому учёт применённого пакета «все регионы» сбрасывается.
    await overlaySync.runExclusive(() async {
      await _withStyleSource(
        kMapPoisSourceId,
        () => controller.setGeoJsonSource(kMapPoisSourceId, featureCollection),
      );

      _invalidateAllRegionsApplied();
    });

    _appliedFavoriteKeys = keys;

    _appliedListenedKeys = listenedKeys;

    _appliedCategoryFilter = _activeCategoryFilter;
  }


  Future<void> _addTrailsLayer(
    List<Trail> trails,
    List<String> trailLocations,
  ) async {

    final controller = _controller;

    if (controller == null) {
      return;
    }

    await controller.addGeoJsonSource(
      kMapTrailsSourceId,
      _trailFeatureCollection(
        trails,
        trailLocations,
        namespaced: _showAllRegions,
      ),
    );

    // Белая подложка (casing) под линиями маршрутов: делает
    // линии визуально плавнее и читаемее на фоне карты.
    //
    // Маршруты добавляются ПОД слоями POI (poi-balls): линии
    // должны быть под маркерами и их подписями, а не поверх них.
    await controller.addLineLayer(
      kMapTrailsSourceId,
      kMapTrailLinesLayerId,
      _trailLineLayerProperties(),
      belowLayerId: kMapPoiBallsLayerId,
    );

    await controller.addLineLayer(
      kMapTrailsSourceId,
      kMapTrailCasingLayerId,
      LineLayerProperties(
        // A2: кант маршрута — из палитры карты (ночью стальной,
        // а не белый).
        lineColor: _mapStyleColors.trailCasingColor,
        lineWidth: _trailCasingWidth(),
        lineOpacity: 0.85,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      belowLayerId: kMapTrailLinesLayerId,
    );
  }
}
