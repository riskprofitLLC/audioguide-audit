// Manifest.fromJson: дефолты пустого JSON, приведение типов num→int/double,
// неизвестные поля игнорируются, геттеры (effectiveSourceLayer, isBoat,
// effectiveBoatSpeedKmh), withName копирует все поля. MapCenter/MapBounds.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/manifest.dart';

const _full = {
  'id': 'kekova',
  'name': 'Остров Кекова',
  'version': 5,
  'language': 'ru',
  'map': '',
  'trails': 'trails.geojson',
  'poi': 'poi.json',
  'audio': 'audio',
  'images': 'images',
  'country': 'Турция',
  'stub': true,
  'sourceLayer': 'lykia',
  'mapCenter': {'lat': 36.6, 'lng': 29.9},
  'mapBounds': {'west': 29.5, 'south': 36.5, 'east': 30.0, 'north': 36.7},
  'islandBounds': {'west': 29.55, 'south': 36.55, 'east': 29.95, 'north': 36.65},
  'hikingForbidden': true,
  'trailNotice': 'Осмотр только с воды',
  'transport': 'boat',
  'boatSpeedKmh': 6.5,
  'poiScaleFactor': 0.55,
  'poiLabelScaleFactor': 0.8,
  'fitZoomAdjustment': -0.5,
  'fitCenterAdjustment': {'lat': 0.01, 'lng': -0.02},
  'trailHitTest': false,
  'unknownFutureField': {'nested': [1, 2, 3]},
};

void main() {
  group('Manifest.fromJson: дефолты', () {
    test('пустой JSON → все поля по умолчанию', () {
      final m = Manifest.fromJson(const {});
      expect(m.id, '');
      expect(m.name, '');
      expect(m.version, 1);
      expect(m.language, 'ru');
      expect(m.map, '');
      expect(m.trails, '');
      expect(m.poi, '');
      expect(m.audio, 'audio');
      expect(m.images, 'images');
      expect(m.country, '');
      expect(m.stub, isFalse);
      expect(m.sourceLayer, isNull);
      expect(m.mapCenter, isNull);
      expect(m.mapBounds, isNull);
      expect(m.islandBounds, isNull);
      expect(m.hikingForbidden, isFalse);
      expect(m.trailNotice, isNull);
      expect(m.transport, isNull);
      expect(m.boatSpeedKmh, isNull);
      expect(m.poiScaleFactor, 1.0);
      expect(m.poiLabelScaleFactor, 1.0);
      expect(m.fitZoomAdjustment, 0.0);
      expect(m.fitCenterAdjustment, isNull);
      expect(m.trailHitTest, isTrue);
    });

    test('неизвестные поля игнорируются, известные читаются', () {
      final m = Manifest.fromJson(_full);
      expect(m.id, 'kekova');
      expect(m.version, 5);
      expect(m.stub, isTrue);
      expect(m.hikingForbidden, isTrue);
      expect(m.trailNotice, 'Осмотр только с воды');
      expect(m.trailHitTest, isFalse);
    });

    test('num приводится: version double → int, double-поля принимают int', () {
      final m = Manifest.fromJson({
        ..._full,
        'version': 7.0,
        'boatSpeedKmh': 8,
        'poiScaleFactor': 1,
        'fitZoomAdjustment': -1,
      });
      expect(m.version, 7);
      expect(m.boatSpeedKmh, 8.0);
      expect(m.poiScaleFactor, 1.0);
      expect(m.fitZoomAdjustment, -1.0);
    });

    test('mapCenter/mapBounds/islandBounds/fitCenterAdjustment разбираются', () {
      final m = Manifest.fromJson(_full);
      expect(m.mapCenter, isA<MapCenter>().having((c) => c.lat, 'lat', 36.6).having((c) => c.lng, 'lng', 29.9));
      expect(m.mapBounds!.west, 29.5);
      expect(m.mapBounds!.north, 36.7);
      expect(m.islandBounds!.east, 29.95);
      expect(m.fitCenterAdjustment!.lat, 0.01);
      expect(m.fitCenterAdjustment!.lng, -0.02);
    });
  });

  group('геттеры Manifest', () {
    test('effectiveSourceLayer: sourceLayer или id', () {
      expect(Manifest.fromJson({..._full, 'sourceLayer': 'lykia'}).effectiveSourceLayer, 'lykia');
      expect(Manifest.fromJson({..._full}..remove('sourceLayer')).effectiveSourceLayer, 'kekova');
    });

    test('isBoat / effectiveBoatSpeedKmh: boat → true, дефолт скорости 8', () {
      final boat = Manifest.fromJson(_full);
      expect(boat.isBoat, isTrue);
      expect(boat.effectiveBoatSpeedKmh, 6.5);

      final walk = Manifest.fromJson({..._full}..remove('transport')..remove('boatSpeedKmh'));
      expect(walk.isBoat, isFalse);
      expect(walk.effectiveBoatSpeedKmh, 8.0);

      final boatNoSpeed = Manifest.fromJson({..._full, 'boatSpeedKmh': null});
      expect(boatNoSpeed.isBoat, isTrue);
      expect(boatNoSpeed.effectiveBoatSpeedKmh, 8.0);
    });
  });

  group('withName', () {
    test('меняет только name, остальные поля — те же ссылки/значения', () {
      final m = Manifest.fromJson(_full);
      final renamed = m.withName('Kekova Island');
      expect(renamed.name, 'Kekova Island');
      expect(renamed.id, m.id);
      expect(renamed.version, m.version);
      expect(renamed.mapCenter, same(m.mapCenter));
      expect(renamed.mapBounds, same(m.mapBounds));
      expect(renamed.islandBounds, same(m.islandBounds));
      expect(renamed.fitCenterAdjustment, same(m.fitCenterAdjustment));
      expect(renamed.trailHitTest, m.trailHitTest);
      expect(renamed.boatSpeedKmh, m.boatSpeedKmh);
      // Исходный не изменился.
      expect(m.name, 'Остров Кекова');
    });
  });

  group('MapCenter / MapBounds', () {
    test('fromJson принимает int и double', () {
      final c = MapCenter.fromJson({'lat': 36, 'lng': 29.5});
      expect(c.lat, 36.0);
      expect(c.lng, 29.5);
      final b = MapBounds.fromJson({'west': 28, 'south': 36, 'east': 30.5, 'north': 37});
      expect(b.west, 28.0);
      expect(b.east, 30.5);
      expect(b.north, 37.0);
    });
  });
}
