/// Единственная формула дистанции по координатам (гаверсинус, метры).
///
/// Раньше копия жила в `LocationService`, вторая — приватными
/// `_distance`/`_rad` в виджете профиля высот (находка audit3-code №4):
/// «без зависимости от сервисов» не имело смысла — метод статический и
/// чистый. Дубль снят: и сервис, и виджеты зовут эту функцию.
library;

import 'dart:math' as math;

/// Дистанция между двумя точками в метрах (радиус Земли 6371000 м).
///
/// Формулы гаверсинусов достаточно для коротких расстояний
/// (несколько километров) — именно на таких работает гид.
double geoDistanceMeters(
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  const earthRadius = 6371000.0;

  final dLat = _toRadians(lat2 - lat1);
  final dLon = _toRadians(lon2 - lon1);

  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_toRadians(lat1)) *
          math.cos(_toRadians(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);

  return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

double _toRadians(double degrees) => degrees * math.pi / 180;