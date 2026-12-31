/// Чистая логика трекинга карты: пороги, геометрия контролов и
/// пересылка предикатов слежения.
///
/// Вынесено из `map_tracking.dart` / `map_state_fields.dart`:
/// константы и предикаты не зависят от виджета и контроллера карты,
/// поэтому тестируются напрямую.
library;

import '../../gps/services/location_gateway.dart';
import '../controllers/follow_camera_controller.dart' as follow_camera_controller;
import '../controllers/gps_status_controller.dart';
import '../presentation/widgets/map_location_status_pill.dart';
import '../../../core/widgets/glass_icon_button.dart';

/// Порог сброса слежения по дрейфу камеры (Б7, замечание
/// Sonnet) — forwarding на FollowCameraController; здесь для
/// регрессионных тестов map_gps_follow.
const double kFollowDropDriftMeters =
    follow_camera_controller.kFollowDropDriftMeters;

/// Сбрасывать ли слежение по дрейфу цели камеры — forwarding на
/// контроллер (логика и предикат живут в FollowCameraController).
bool shouldDropFollowing(double driftMeters) =>
    follow_camera_controller.shouldDropFollowing(driftMeters);

/// Порог «карта повёрнута» для кнопки «Север/юг» (правый низ):
/// микросдвиги анимаций не должны зажигать подсветку.
const double kCompassRotatedDegrees = 0.5;

/// Сторона стеклянной кнопки карты — единый источник геометрии
/// контролов ([GlassIconButtonSize]).
final double kMapControlExtent = GlassIconButtonSize.regular.size;

/// Правая граница единого слота верхнего левого угла (A2):
/// содержимое не заезжает под правый верхний кластер —
/// QR + «дерево» (~96 px) плюс воздух до края.
final double kTopSlotRightPlain = kMapControlExtent * 2 + 8 + 16;

/// То же при подсветке ?poi=/?trail= : перед кластером стоит
/// пилюля «К описанию» (~115 px).
final double kTopSlotRightHighlight = kTopSlotRightPlain + 115 + 8;

/// Страховочный таймер подлёта к позиции пользователя.
///
/// `onCameraIdle` обычно приходит по окончании анимации, но если
/// цель совпадает с текущей камерой — анимации нет и события не
/// будет. Через этот срок подлёт считается отыгравшим.
const Duration kLocateFlightGuard = Duration(seconds: 6);

/// Порог «грубой» точности автогида — тот же, что у вотчера
/// (A11, 18-й проход): при превышении дольше [kPoorAccuracyDelay]
/// объясняем, почему гид молчит.
const double kPoorAccuracyMeters = 100;

/// Как долго грубая точность должна тянуться для подсказки.
const Duration kPoorAccuracyDelay = Duration(seconds: 20);

/// Статус плашки по статусу разрешения (B3).
///
/// A11 (18-й проход): `unknown` → [MapLocationStatus.none] —
/// «не смогли проверить» НЕ «нет разрешения», плашку не трогаем.
MapLocationStatus mapLocationStatusFromPermission(
  LocationPermissionStatus status,
) =>
    GpsStatusController.statusFromPermission(status);
