// Тесты курса пользователя (map_course.dart): скорость по смещению,
// свежесть курса, подмешивание курса в позицию маркера.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/gps/models/user_position.dart';
import 'package:island_guide/features/map/services/map_course.dart';

UserPosition _pos({
  double lat = 36.0,
  double lng = 29.0,
  double? speed,
  double? heading,
  DateTime? at,
}) =>
    UserPosition(
      latitude: lat,
      longitude: lng,
      speed: speed,
      heading: heading,
      timestamp: at,
    );

void main() {
  group('computeSpeedMps', () {
    final t0 = DateTime(2026, 1, 1, 12);

    test('null без предыдущей позиции', () {
      expect(computeSpeedMps(null, _pos(at: t0)), isNull);
    });

    test('null без меток времени', () {
      expect(computeSpeedMps(_pos(), _pos()), isNull);
      expect(computeSpeedMps(_pos(at: t0), _pos()), isNull);
    });

    test('null при слишком малом интервале (<0.5 с)', () {
      final a = _pos(at: t0);
      final b = _pos(lat: 36.001, at: t0.add(const Duration(milliseconds: 400)));

      expect(computeSpeedMps(a, b), isNull);
    });

    test('скорость = смещение / время', () {
      final a = _pos(at: t0);
      // ~111 м на 0.001° широты за 10 с ≈ 11.1 м/с.
      final b = _pos(lat: 36.001, at: t0.add(const Duration(seconds: 10)));

      final speed = computeSpeedMps(a, b);

      expect(speed, isNotNull);
      expect(speed!, closeTo(11.1, 0.5));
    });
  });

  group('freshCourse', () {
    final now = DateTime(2026, 1, 1, 12);

    test('null без курса или времени', () {
      expect(freshCourse(course: null, at: now, speedMps: 5, now: now), isNull);
      expect(freshCourse(course: 90, at: null, speedMps: 5, now: now), isNull);
    });

    test('устаревший курс (>5 с) не используется', () {
      expect(
        freshCourse(
          course: 90,
          at: now.subtract(const Duration(seconds: 6)),
          speedMps: 5,
          now: now,
        ),
        isNull,
      );
    });

    test('медленное движение (<0.8 м/с) — курс не используется', () {
      expect(
        freshCourse(course: 90, at: now, speedMps: 0.5, now: now),
        isNull,
      );
      expect(
        freshCourse(course: 90, at: now, speedMps: null, now: now),
        isNull,
      );
    });

    test('свежий курс при движении возвращается', () {
      expect(
        freshCourse(course: 90, at: now, speedMps: 3, now: now),
        90,
      );
    });
  });

  group('withCourse', () {
    test('позиция с heading и speed возвращается как есть', () {
      final p = _pos(speed: 2, heading: 45);

      expect(identical(withCourse(p, course: 90, speed: 5), p), isTrue);
    });

    test('подмешивает курс и скорость, когда платформа их не дала', () {
      final p = _pos();
      final merged = withCourse(p, course: 123, speed: 4.5);

      expect(merged.heading, 123);
      expect(merged.speed, 4.5);
      expect(merged.latitude, p.latitude);
    });

    test('платформенная скорость важнее вычисленной', () {
      final p = _pos(speed: 7);
      final merged = withCourse(p, course: 10, speed: 4.5);

      expect(merged.speed, 7);
      expect(merged.heading, 10);
    });
  });
}
