// Тесты резолва фич карты в объекты данных
// (map_feature_resolution.dart): составные id, режим «все регионы».

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/services/map_feature_resolution.dart';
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

void main() {
  final pois = [_poi('poi-01'), _poi('poi-01'), _poi('poi-02')];
  final poiLocations = ['gemiler', 'antalya', 'gemiler'];
  final trails = [_trail('trail-01'), _trail('trail-01')];
  final trailLocations = ['gemiler', 'antalya'];

  group('resolvePoiFeature', () {
    test('null и пустая строка — null', () {
      expect(
        resolvePoiFeature(
          pois: pois,
          poiLocations: poiLocations,
          featureId: null,
          showAllRegions: false,
          currentLocationId: 'gemiler',
        ),
        isNull,
      );
      expect(
        resolvePoiFeature(
          pois: pois,
          poiLocations: poiLocations,
          featureId: '',
          showAllRegions: false,
          currentLocationId: 'gemiler',
        ),
        isNull,
      );
    });

    test('обычный режим: поиск по исходному id без локации', () {
      final found = resolvePoiFeature(
        pois: pois,
        poiLocations: poiLocations,
        featureId: 'poi-01',
        showAllRegions: false,
        currentLocationId: 'antalya',
      );

      expect(found?.$1.id, 'poi-01');
      expect(found?.$2, 'gemiler'); // первый дубль
    });

    test('все регионы: составной id резолвится в свою локацию', () {
      final found = resolvePoiFeature(
        pois: pois,
        poiLocations: poiLocations,
        featureId: 'antalya/poi-01',
        showAllRegions: true,
        currentLocationId: 'gemiler',
      );

      expect(found?.$2, 'antalya');
    });

    test('все регионы: битый составной id — null', () {
      expect(
        resolvePoiFeature(
          pois: pois,
          poiLocations: poiLocations,
          featureId: 'poi-01',
          showAllRegions: true,
          currentLocationId: 'gemiler',
        ),
        isNull,
      );
      expect(
        resolvePoiFeature(
          pois: pois,
          poiLocations: poiLocations,
          featureId: '/poi-01',
          showAllRegions: true,
          currentLocationId: 'gemiler',
        ),
        isNull,
      );
    });

    test('все регионы: неизвестная локация — null', () {
      expect(
        resolvePoiFeature(
          pois: pois,
          poiLocations: poiLocations,
          featureId: 'kekova/poi-01',
          showAllRegions: true,
          currentLocationId: 'gemiler',
        ),
        isNull,
      );
    });
  });

  group('resolveTrailFeature', () {
    test('обычный режим: поиск по исходному id', () {
      final found = resolveTrailFeature(
        trails: trails,
        trailLocations: trailLocations,
        featureId: 'trail-01',
        showAllRegions: false,
        currentLocationId: 'gemiler',
      );

      expect(found?.$2, 'gemiler');
    });

    test('все регионы: составной id резолвится в свою локацию', () {
      final found = resolveTrailFeature(
        trails: trails,
        trailLocations: trailLocations,
        featureId: 'antalya/trail-01',
        showAllRegions: true,
        currentLocationId: 'gemiler',
      );

      expect(found?.$2, 'antalya');
    });

    test('null/пустой/битый id — null', () {
      for (final id in [null, '', '/trail-01', 'trail-01/']) {
        expect(
          resolveTrailFeature(
            trails: trails,
            trailLocations: trailLocations,
            featureId: id,
            showAllRegions: true,
            currentLocationId: 'gemiler',
          ),
          isNull,
        );
      }
    });
  });

  group('findPoiInLocation / findTrailInLocation', () {
    test('находит только в указанной локации', () {
      expect(
        findPoiInLocation(pois, poiLocations, 'poi-01', 'antalya')?.$2,
        'antalya',
      );
      expect(
        findPoiInLocation(pois, poiLocations, 'poi-01', 'kekova'),
        isNull,
      );
      expect(
        findTrailInLocation(trails, trailLocations, 'trail-01', 'antalya')?.$2,
        'antalya',
      );
      expect(
        findTrailInLocation(trails, trailLocations, 'trail-01', 'kekova'),
        isNull,
      );
    });
  });
}
