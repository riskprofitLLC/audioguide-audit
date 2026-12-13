// Тесты подгонки камеры под данные (map_camera_fit.dart):
// выбор маршрутов/точки для fit, итоговая камера, фильтр по локации.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/services/map_camera_fit.dart';
import 'package:island_guide/features/content/models/manifest.dart';
import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/features/trails/models/trail.dart';
import 'package:island_guide/features/trails/models/trail_point.dart';

Poi _poi(String id, {double lat = 36.5, double lng = 29.0}) => Poi(
      id: id,
      title: id,
      latitude: lat,
      longitude: lng,
    );

Trail _trail(String id, {double lat = 36.5, double lng = 29.0}) => Trail(
      id: id,
      name: id,
      points: [
        TrailPoint(id: 'a', latitude: lat, longitude: lng, order: 0),
        TrailPoint(id: 'b', latitude: lat + 0.01, longitude: lng + 0.01, order: 1),
      ],
    );

void main() {
  const size = Size(400, 800);

  group('selectFitTrails', () {
    final trails = [_trail('trail-01'), _trail('trail-02')];

    test('без выделения — все маршруты', () {
      expect(selectFitTrails(trails, null), trails);
      expect(selectFitTrails(trails, ''), trails);
    });

    test('выделенный маршрут — только он', () {
      expect(selectFitTrails(trails, 'trail-02').map((t) => t.id), ['trail-02']);
    });

    test('неизвестный выделенный id — все маршруты', () {
      expect(selectFitTrails(trails, 'trail-99'), trails);
    });
  });

  group('findHighlightPoi', () {
    final pois = [_poi('poi-01'), _poi('poi-02')];

    test('null/пусто — null', () {
      expect(findHighlightPoi(pois, null), isNull);
      expect(findHighlightPoi(pois, ''), isNull);
    });

    test('находит точку по id', () {
      expect(findHighlightPoi(pois, 'poi-02')?.id, 'poi-02');
    });

    test('неизвестный id — null', () {
      expect(findHighlightPoi(pois, 'poi-99'), isNull);
    });
  });

  group('computeFitCamera', () {
    test('выделенная точка — камера zoom 15 на ней', () {
      final camera = computeFitCamera(
        manifest: null,
        trails: const [],
        pois: [_poi('poi-01', lat: 36.7, lng: 29.3)],
        size: size,
        highlightPoiId: 'poi-01',
      );

      expect(camera, isNotNull);
      expect(camera!.target.latitude, 36.7);
      expect(camera.target.longitude, closeTo(29.3, 1e-9));
      expect(camera.zoom, kMapHighlightPoiZoom);
    });

    test('выделение маршрута важнее выделения точки', () {
      final camera = computeFitCamera(
        manifest: null,
        trails: [_trail('trail-01', lat: 36.1, lng: 29.1)],
        pois: [_poi('poi-01', lat: 36.9, lng: 29.9)],
        size: size,
        highlightTrailId: 'trail-01',
        highlightPoiId: 'poi-01',
      );

      expect(camera, isNotNull);
      // Камера подогнана под маршрут, а не на точку.
      expect(camera!.target.latitude, closeTo(36.105, 0.01));
    });

    test('нет данных — null (вызывающий берёт камеру манифеста)', () {
      expect(
        computeFitCamera(
          manifest: null,
          trails: const [],
          pois: const [],
          size: size,
        ),
        isNull,
      );
    });

    test('границы данных объединяются с сушей манифеста', () {
      const manifest = Manifest(
        id: 'test',
        name: 'test',
        country: 'TR',
        version: 1,
        language: 'ru',
        map: '',
        trails: '',
        poi: '',
        audio: '',
        images: '',
        islandBounds: MapBounds(
          west: 28.0,
          south: 36.0,
          east: 30.0,
          north: 37.0,
        ),
      );

      final camera = computeFitCamera(
        manifest: manifest,
        trails: const [],
        pois: [_poi('poi-01', lat: 36.5, lng: 29.0)],
        size: size,
      );

      expect(camera, isNotNull);
      // Центр объединения границ суши и точки.
      expect(camera!.target.latitude, closeTo(36.5, 0.001));
      expect(camera.target.longitude, closeTo(29.0, 0.001));
    });

    test('выделенный маршрут НЕ объединяется с сушей манифеста', () {
      const manifest = Manifest(
        id: 'test',
        name: 'test',
        country: 'TR',
        version: 1,
        language: 'ru',
        map: '',
        trails: '',
        poi: '',
        audio: '',
        images: '',
        islandBounds: MapBounds(
          west: 28.0,
          south: 36.0,
          east: 30.0,
          north: 37.0,
        ),
      );

      final camera = computeFitCamera(
        manifest: manifest,
        trails: [_trail('trail-01', lat: 36.1, lng: 29.1)],
        pois: const [],
        size: size,
        highlightTrailId: 'trail-01',
      );

      expect(camera, isNotNull);
      // Центр только маршрута, а не объединения с островом.
      expect(camera!.target.latitude, closeTo(36.105, 0.01));
      expect(camera.target.longitude, closeTo(29.105, 0.01));
    });
  });

  group('filterByLocation', () {
    test('оставляет только элементы своей локации', () {
      final items = ['a', 'b', 'c', 'd'];
      final locations = ['x', 'y', 'x', 'y'];

      expect(filterByLocation(items, locations, 'x'), ['a', 'c']);
      expect(filterByLocation(items, locations, 'y'), ['b', 'd']);
      expect(filterByLocation(items, locations, 'z'), isEmpty);
    });
  });
}
