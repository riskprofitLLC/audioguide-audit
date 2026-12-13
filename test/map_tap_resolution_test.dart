// Тесты резолва тапа по карте (map_tap_resolution.dart):
// кластер / POI / маршрут / ничего.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/services/map_tap_resolution.dart';
import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/features/trails/models/trail.dart';
import 'package:island_guide/features/trails/models/trail_point.dart';

Poi _poi(String id) => Poi(id: id, title: id, latitude: 36.0, longitude: 29.0);

Trail _trail(String id) => Trail(
      id: id,
      name: id,
      points: const [
        TrailPoint(id: 'a', latitude: 36.0, longitude: 29.0, order: 0),
        TrailPoint(id: 'b', latitude: 36.001, longitude: 29.001, order: 1),
      ],
    );

Map<String, dynamic> _feature(Map<String, dynamic> properties) => {
      'type': 'Feature',
      'properties': properties,
      'geometry': {'type': 'Point', 'coordinates': [29.0, 36.0]},
    };

void main() {
  final pois = [_poi('poi-01'), _poi('poi-01')];
  final poiLocations = ['gemiler', 'antalya'];
  final trails = [_trail('trail-01'), _trail('trail-01')];
  final trailLocations = ['gemiler', 'antalya'];

  TapResolution resolve(
    List<dynamic> features, {
    bool showAllRegions = false,
  }) =>
      resolveTapFeatures(
        features: features,
        showAllRegions: showAllRegions,
        pois: pois,
        poiLocations: poiLocations,
        trails: trails,
        trailLocations: trailLocations,
      );

  test('пустой ответ — TapNothing', () {
    expect(resolve(const []), isA<TapNothing>());
  });

  test('только кластер — TapZoomCluster', () {
    final result = resolve([
      _feature({'point_count': 5}),
    ]);

    expect(result, isA<TapZoomCluster>());
  });

  test('кластер + одиночная точка — открывается точка, не зум', () {
    final result = resolve([
      _feature({'point_count': 5}),
      _feature({'id': 'poi-01'}),
    ]);

    expect(result, isA<TapOpenPoi>());
    expect((result as TapOpenPoi).poi.id, 'poi-01');
  });

  test('обычный режим: POI по полю id', () {
    final result = resolve([
      _feature({'id': 'poi-01'}),
    ]);

    expect(result, isA<TapOpenPoi>());
    expect((result as TapOpenPoi).locationId, 'gemiler');
  });

  test('все регионы: POI по poiId + locationId', () {
    final result = resolve(
      [
        _feature({'poiId': 'poi-01', 'locationId': 'antalya'}),
      ],
      showAllRegions: true,
    );

    expect(result, isA<TapOpenPoi>());
    expect((result as TapOpenPoi).locationId, 'antalya');
  });

  test('все регионы: неизвестная локация — TapNothing', () {
    final result = resolve(
      [
        _feature({'poiId': 'poi-01', 'locationId': 'kekova'}),
      ],
      showAllRegions: true,
    );

    expect(result, isA<TapNothing>());
  });

  test('маршрут по trailId', () {
    final result = resolve([
      _feature({'trailId': 'trail-01'}),
    ]);

    expect(result, isA<TapOpenTrail>());
    expect((result as TapOpenTrail).locationId, 'gemiler');
  });

  test('все регионы: маршрут по trailId + locationId', () {
    final result = resolve(
      [
        _feature({'trailId': 'trail-01', 'locationId': 'antalya'}),
      ],
      showAllRegions: true,
    );

    expect(result, isA<TapOpenTrail>());
    expect((result as TapOpenTrail).locationId, 'antalya');
  });

  test('неизвестный id — TapNothing', () {
    expect(resolve([_feature({'id': 'poi-99'})]), isA<TapNothing>());
    expect(resolve([_feature({'trailId': 'trail-99'})]), isA<TapNothing>());
  });

  test('фича без свойств — TapNothing', () {
    expect(resolve([_feature({})]), isA<TapNothing>());
  });
}
