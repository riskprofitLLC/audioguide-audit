// Тесты геометрических расчётов (дистанция по гаверсинусам).

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/utils/geo_distance.dart';
import 'package:island_guide/features/gps/services/location_service.dart';

void main() {
  group('LocationService.distanceMeters', () {

    test('нулевая дистанция между одинаковыми точками', () {

      final distance = LocationService.distanceMeters(
        43.0, 131.9,
        43.0, 131.9,
      );

      expect(distance, lessThan(1));
    });

    test('один градус широты ≈ 111 км', () {

      final distance = LocationService.distanceMeters(
        43.0, 131.9,
        44.0, 131.9,
      );

      expect(distance, closeTo(111190, 500));
    });

    test('километр на широте ~43°', () {

      final distance = LocationService.distanceMeters(
        43.0142866, 131.930279,
        43.0142866, 131.9428,
      );

      expect(distance, greaterThan(900));
      expect(distance, lessThan(1100));
    });

    test('перестановка точек не меняет дистанцию', () {

      final a = LocationService.distanceMeters(
        42.9, 131.8,
        43.05, 131.95,
      );

      final b = LocationService.distanceMeters(
        43.05, 131.95,
        42.9, 131.8,
      );

      expect(a, closeTo(b, 0.01));
    });
  });

  // Единственная копия гаверсинуса (находка audit3-code №4): сервис и
  // виджет профиля высот зовут один модуль — сверяем, что не разошлись.
  group('geoDistanceMeters — единственная формула', () {
    test('совпадает с LocationService.distanceMeters', () {
      for (final pair in <List<double>>[
        [43.0, 131.9, 44.0, 131.9],
        [36.18, 30.39, 36.89, 30.70],
        [42.9, 131.8, 43.05, 131.95],
      ]) {
        expect(
          geoDistanceMeters(pair[0], pair[1], pair[2], pair[3]),
          LocationService.distanceMeters(pair[0], pair[1], pair[2], pair[3]),
        );
      }
    });

    test('один градус широты ≈ 111 км', () {
      expect(
        geoDistanceMeters(43.0, 131.9, 44.0, 131.9),
        closeTo(111190, 500),
      );
    });

    test('одинаковые точки дают нулевую дистанцию', () {
      expect(geoDistanceMeters(43.0, 131.9, 43.0, 131.9), lessThan(1));
    });
  });
}
