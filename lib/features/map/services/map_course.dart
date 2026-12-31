/// Курс пользователя: скорость по смещению, свежесть курса,
/// подмешивание курса в позицию для маркера.
///
/// Вынесено из map_tracking.dart — чистая логика без виджета и
/// контроллера карты.
library;

import '../../gps/models/user_position.dart';
import '../../gps/services/location_service.dart';

/// Максимальный возраст курса, при котором он ещё «живой».
const Duration kCourseFreshAge = Duration(seconds: 5);

/// Минимальная скорость для использования курса (м/с).
const double kCourseMinSpeedMps = 0.8;

/// Скорость по смещению и времени между фиксами (м/с).
///
/// `null` — считать нельзя (нет меток времени или интервал < 0.5 с).
double? computeSpeedMps(UserPosition? from, UserPosition to) {
  if (from == null) {
    return null;
  }

  final fromAt = from.timestamp;
  final toAt = to.timestamp;

  if (fromAt == null || toAt == null) {
    return null;
  }

  final dt = toAt.difference(fromAt).inMilliseconds / 1000;

  if (dt < 0.5) {
    return null;
  }

  final moved = LocationService.distanceMeters(
    from.latitude,
    from.longitude,
    to.latitude,
    to.longitude,
  );

  return moved / dt;
}

/// Свежий ли курс: не старше [maxAge] и скорость выше [minSpeedMps].
/// У стоящего/давно не двигавшегося — `null`.
double? freshCourse({
  required double? course,
  required DateTime? at,
  required double? speedMps,
  required DateTime now,
  Duration maxAge = kCourseFreshAge,
  double minSpeedMps = kCourseMinSpeedMps,
}) {
  if (course == null || at == null) {
    return null;
  }

  if (now.difference(at) > maxAge) {
    return null;
  }

  if (speedMps == null || speedMps < minSpeedMps) {
    return null;
  }

  return course;
}

/// Позиция с подмешанным курсом и скоростью (для маркера):
/// конус направления рисуется только при свежем движении.
UserPosition withCourse(
  UserPosition position, {
  required double? course,
  required double? speed,
}) {
  if (position.heading != null && position.speed != null) {
    return position;
  }

  return UserPosition(
    latitude: position.latitude,
    longitude: position.longitude,
    accuracy: position.accuracy,
    speed: position.speed ?? speed,
    heading: position.heading ?? course,
    timestamp: position.timestamp,
  );
}
