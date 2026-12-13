part of 'map_widget.dart';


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


/// Обработка тапов по фичам карты (POI и маршруты) и показ
/// соответствующих нижних шитов.
///
/// Вынесены из `_MapWidgetState` в отдельный файл, чтобы уменьшить
/// размер основного файла карты.
mixin _MapTapsMixin on _MapOverlaysMixin {

  /// Обработчик тапа по фиче (POI или маршрут).
  ///
  /// На web maplibre не сохраняет топ-левел id фичи (строковые id
  /// GeoJSON превращаются в 0), поэтому полезную нагрузку берём
  /// из properties через запрос фич в точке.
  void _handleFeatureTap(
    Point<double> point,
    LatLng coordinates,
    String id,
    String layerId,
    Annotation? annotation,
  ) {

    AppLogger.info(
      '[MapWidget] featureTap point=(${point.x},${point.y}) '
      'lat=${coordinates.latitude} lng=${coordinates.longitude} '
      'id=$id layer=$layerId',
    );

    _findTappedItem(point, id, layerId);
  }


  Future<void> _findTappedItem(
    Point<double> point,
    String payloadId,
    String layerId,
  ) async {
    // AU-X5: метка входа в разрешение тапа — связывает стек ошибки
    // с конкретным шагом (включено только при трассировке).
    mapTraceStep('tap:enter layer=$layerId id=$payloadId');

    AppLogger.info(
      '[MapWidget] _findTappedItem layer=$layerId payloadId=$payloadId '
      'pois=${_pois.length} trails=${_trails.length}',
    );

    // Тап по кластеру НЕ обрабатывается заранее: круг кластера
    // перекрывает одиночный маркер в той же точке, и ранний возврат
    // приближал карту вместо шторки точки. Решение принимает общий
    // резолв ниже — предпочитая не-кластерную фичу
    // (preferredTapFeature).
    switch (tapTargetForLayer(layerId)) {
      case TapLayerTarget.poi:
        final found = _resolvePoiFeature(payloadId);

        if (found != null) {

          // Открытие шторки — fire-and-forget из обработчика тапа.
          unawaited(_showPoiInfo(found.$1, locationId: found.$2));

          return;
        }

      case TapLayerTarget.trail:
        // Кабель (casing) рисуется под линией, но maplibre может отдать
        // его верхним в точке тапа — резолвим как линию маршрута.
        final found = _resolveTrailFeature(payloadId);

        if (found != null) {

          unawaited(_showTrailInfo(found.$1, locationId: found.$2));

          return;
        }

      case TapLayerTarget.other:
        break;
    }

    final controller = _controller;

    if (controller == null) {

      return;
    }

    // Hit-test линий маршрутов — только если трейлы реально
    // загружены: в локации без маршрутов слой `trail-lines` не
    // создаётся, а запрос несуществующего слоя роняет весь резолв
    // тапа (TASK MAP-TWO-BUGS). Флаг манифеста trailHitTest (P2)
    // действует вне режима «все регионы».
    final hitTestTrails = shouldHitTestTrails(
      trailsLoaded: _trails.isNotEmpty,
      showAllRegions: _showAllRegions,
      manifestHitTest: _manifest?.trailHitTest ?? true,
    );

    final requested = buildTapQueryLayerIds(
      preview: widget.preview,
      hitTestTrails: hitTestTrails,
    );

    // На web фильтрация по стилю живёт внутри запроса (JS getStyle),
    // на нативных читаем слои контроллером; null — прочитать не
    // удалось, фильтрации нет.
    final styleLayers = kIsWeb ? null : await _mapStyleLayerIds();

    final layerIds = filterExistingLayers(requested, styleLayers);

    if (layerIds.isEmpty) {
      return;
    }

    List<dynamic> features;

    try {
      // На web плагинный запрос фич мёртв при работающем пульсе
      // подсветки: его гейт isStyleLoaded почти всегда закрыт (каждый
      // paint-сет пульса помечает источник перезагрузкой). Запрашиваем
      // напрямую через JS-API — см. map_feature_query_web.dart.
      features = kIsWeb
          ? await queryMapFeaturesAtPoint(point.x, point.y, layerIds)
          : await controller.queryRenderedFeatures(
              point,
              layerIds,
              null,
            );
    } catch (error, stack) {
      // Запрос фич не должен ронять резолв тапа: без ответа шторка
      // просто не откроется, но и следующая попытка тапа работает.
      AppLogger.warning(
        '[MapWidget] запрос фич в точке тапа упал: $error',
      );
      // AU-X5: полный стек — только при включённой трассировке.
      mapTraceError('tap:queryRenderedFeatures', error, stack);

      return;
    }

    AppLogger.info(
      '[MapWidget] queryRenderedFeatures at ($point) -> ${features.length} features',
    );

    if (features.isEmpty || !mounted) {

      return;
    }

    final resolution = resolveTapFeatures(
      features: features,
      showAllRegions: _showAllRegions,
      pois: _pois,
      poiLocations: _poiLocations,
      trails: _trails,
      trailLocations: _trailLocations,
    );

    switch (resolution) {
      case TapZoomCluster():
        // В точке только кластер(ы): приближаем карту, чтобы группа
        // распалась на отдельные точки.
        await controller.animateCamera(
          CameraUpdate.zoomBy(2, Offset(point.x, point.y)),
        );

      case TapOpenPoi(:final poi, :final locationId):
        // Открытие шторки — fire-and-forget из обработчика тапа.
        unawaited(_showPoiInfo(poi, locationId: locationId));

      case TapOpenTrail(:final trail, :final locationId):
        unawaited(_showTrailInfo(trail, locationId: locationId));

      case TapNothing():
        // Точка есть в источнике карты, но ещё не в списках данных
        // (гонка с фоновой догрузкой всех регионов): молчаливое
        // «ничего не произошло» выглядело как отказ тапа.
        final properties = (preferredTapFeature(features) ??
                features.first as Map)['properties'] as Map?;
        final poiId = properties?['poiId'] ?? properties?['id'];

        if (poiId != null) {
          AppLogger.warning(
            '[MapWidget] тап по POI '
            '${properties?['locationId'] ?? ''}/$poiId не резолвится: '
            'точки нет в загруженных данных',
          );
        }
    }
  }


  /// Слои, реально существующие в стиле карты (нативные платформы).
  ///
  /// Ошибка чтения или отсутствие контроллера — null: фильтровать
  /// нечем, запрос уйдёт как есть, а его падение ловит вызывающий.
  Future<Set<String>?> _mapStyleLayerIds() async {
    final controller = _controller;

    if (controller == null) {
      return null;
    }

    try {
      final ids = await controller.getLayerIds();

      return ids.cast<String>().toSet();
    } catch (error, stack) {
      AppLogger.warning(
        '[MapWidget] не удалось прочитать слои стиля: $error',
      );
      mapTraceError('tap:getLayerIds', error, stack);

      return null;
    }
  }

  Future<void> _showPoiInfo(
    Poi poi, {
    required String locationId,
  }) async {

    // Защита от наслоения шторок: на web канвас maplibre получает
    // тапы даже поверх открытого шита, и без этой проверки тап по
    // фотографии в галерее снова открывал бы шит того же/другого POI.
    if (_sheetOpen) {

      AppLogger.info(
        '[MapWidget] skip PoiInfoSheet ${poi.id} — шит уже открыт',
      );

      return;
    }

    AppLogger.info('[MapWidget] show PoiInfoSheet ${poi.id} ${poi.title}');

    _sheetOpen = true;

    acquireMapInputLock();

    // Пилюля мини-плеера не должна висеть поверх шторки.
    // Синхронный throw (контекст без Navigator) не должен
    // оставлять счётчик поднятым — как в showAppBottomSheet
    // (баг 16, замечания Sonnet).
    modalSheetOpenCount.value++;

    // TASK V: шторка POI — единственная модальная поверхность.
    // Чужие поверхности гасятся ДО push и их закрывание ЖДЁТСЯ:
    // push в навигатор с незавершённой анимацией pop отменяет pop,
    // и две шторки остаются в дереве (эталон — showAppBottomSheet).
    final parentId = ActiveModalScope.maybeIdOf(context);

    final pendingClose = closeUnrelatedModalSurfaces(parentId);

    int? surfaceId;

    try {
      if (pendingClose != null) {
        await pendingClose;

        if (!mounted) {
          return;
        }
      }

      surfaceId = beginSingleModalSurface(context);

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        sheetAnimationStyle: AppTheme.sheetAnimationStyle,
        // Лист «со стопами» (1d, 12-й проход): старт на прежних
        // 70% (верх карты виден, как раньше), вверх — до 95% для
        // длинных описаний; резкий утяг вниз (ниже 0.45) —
        // закрывает шторку, как прежний «жест вниз».
        builder: (context) => ActiveModalScope(
          surfaceId: surfaceId!,
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            minChildSize: 0.45,
            maxChildSize: 0.95,
            snap: true,
            snapSizes: const [0.7],
            builder: (context, scrollController) => PoiInfoSheet(
              poi: poi,
              islandId: locationId,
              scrollController: scrollController,
            ),
          ),
        ),
      );
    } finally {
      _sheetOpen = false;

      releaseMapInputLock();

      modalSheetOpenCount.value--;

      final closedSurface = surfaceId;

      if (closedSurface != null) {
        endSingleModalSurface(closedSurface);
      }
    }

    // Закрытие шторки глушит только трек ЭТОЙ точки (A4, 10-й
    // проход): звучащий автогид/фоновый рассказ другой точки —
    // фон путешествия, его закрытие карточки не касается.
    if (!mounted) {
      return;
    }

    final service = ref.read(audioPlayerServiceProvider);

    if (shouldStopAfterPoiSheetClose(
      service.currentFile,
      poi,
      locationId,
    )) {
      await service.stop();
    }
  }


  Future<void> _showTrailInfo(
    Trail trail, {
    required String locationId,
  }) async {

    if (_sheetOpen) {

      AppLogger.info(
        '[MapWidget] skip TrailInfoSheet ${trail.id} — шит уже открыт',
      );

      return;
    }

    AppLogger.info('[MapWidget] show TrailInfoSheet ${trail.id} ${trail.name}');

    _sheetOpen = true;

    acquireMapInputLock();

    // Пилюля мини-плеера не должна висеть поверх шторки.
    // Синхронный throw (контекст без Navigator) не оставляет
    // счётчик поднятым — как в showAppBottomSheet (баг 16,
    // замечания Sonnet).
    modalSheetOpenCount.value++;

    // TASK V: шторка маршрута — единственная модальная поверхность.
    // Чужие поверхности гасятся ДО push и их закрывание ЖДЁТСЯ:
    // push в навигатор с незавершённой анимацией pop отменяет pop,
    // и две шторки остаются в дереве (эталон — showAppBottomSheet).
    final parentId = ActiveModalScope.maybeIdOf(context);

    final pendingClose = closeUnrelatedModalSurfaces(parentId);

    int? surfaceId;

    try {
      if (pendingClose != null) {
        await pendingClose;

        if (!mounted) {
          return;
        }
      }

      surfaceId = beginSingleModalSurface(context);

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        sheetAnimationStyle: AppTheme.sheetAnimationStyle,
        // Лист «со стопами» — как шторка POI (1d, 12-й проход):
        // резкий утяг вниз закрывает, как прежний «жест вниз».
        builder: (context) => ActiveModalScope(
          surfaceId: surfaceId!,
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            minChildSize: 0.45,
            maxChildSize: 0.95,
            snap: true,
            snapSizes: const [0.7],
            builder: (context, scrollController) => TrailInfoSheet(
              trail: trail,
              islandId: locationId,
              scrollController: scrollController,
              // A8: тип перемещения — из манифеста ЛОКАЦИИ тапа, а не
              // текущей (в «всех регионах» бейдж брал чужую локацию).
              isBoat: ref
                      .read(islandManifestFamily(locationId))
                      .value
                      ?.isBoat ??
                  false,
              // Кадры — только фото ТОЧЕК МАРШРУТА (P1-3, 7-й проход):
              // общий хелпер с галереей страницы маршрута; в режиме
              // «все регионы» сначала фильтруем POI по локации.
              imagePaths: trailGalleryImages(
                [
                  for (var i = 0; i < _pois.length; i++)
                    if (_poiLocations[i] == locationId) _pois[i],
                ],
                trail.id,
              ),
              // Точки маршрута: счётчик и каскад ключей избранного
              // для звезды в шторке (P1-3).
              poiCount: [
                for (var i = 0; i < _pois.length; i++)
                  if (_poiLocations[i] == locationId &&
                      _pois[i].trailIds.contains(trail.id))
                    _pois[i],
              ].length,
              cascadeKeys: [
                for (var i = 0; i < _pois.length; i++)
                  if (_poiLocations[i] == locationId &&
                      _pois[i].trailIds.contains(trail.id))
                    '$locationId/${_pois[i].id}',
              ],
            ),
          ),
        ),
      );
    } finally {
      // Прежний код снимал счётчик в whenComplete: синхронный
      // throw showModalBottomSheet (контекст без Navigator)
      // обходил его — счётчик оставался поднятым навсегда, и
      // мини-плеер прятался до конца сессии.
      _sheetOpen = false;

      releaseMapInputLock();

      modalSheetOpenCount.value--;

      final closedSurface = surfaceId;

      if (closedSurface != null) {
        endSingleModalSurface(closedSurface);
      }
    }
  }
}
