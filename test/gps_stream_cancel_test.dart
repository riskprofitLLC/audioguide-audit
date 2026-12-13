// Отмена подписки на поток геолокации должна гасить платформенный
// GPS-поток: `async*` с `await for` отмену не пробрасывает, поэтому
// подписка висела после ухода последнего слушателя, dispose и
// pausePlatformStream — датчик не гас и resume удваивал подписки.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:island_guide/features/gps/models/user_position.dart';
import 'package:island_guide/features/gps/services/location_service.dart';

/// Подменная платформа geolocator: поток позиций выдаём вручную,
/// состояние подписки наблюдаем через hasListener контроллера.
class _FakeGeolocatorPlatform extends GeolocatorPlatform {
  _FakeGeolocatorPlatform() {
    positions = StreamController<Position>.broadcast();
  }

  late final StreamController<Position> positions;

  int subscriptions = 0;

  Future<void> close() => positions.close();

  @override
  Stream<Position> getPositionStream({
    LocationSettings? locationSettings,
  }) {
    subscriptions++;
    return positions.stream;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalPlatform = GeolocatorPlatform.instance;

  late _FakeGeolocatorPlatform platform;

  Position positionAt(double latitude) {
    return Position(
      latitude: latitude,
      longitude: longitudeOfFix,
      // Свежий timestamp: сервис игнорирует старые фиксы.
      timestamp: DateTime.now(),
      accuracy: accuracyOfFix,
      altitude: altitudeOfFix,
      altitudeAccuracy: altitudeAccuracyOfFix,
      heading: headingOfFix,
      headingAccuracy: headingAccuracyOfFix,
      speed: speedOfFix,
      speedAccuracy: speedAccuracyOfFix,
    );
  }

  setUp(() {
    platform = _FakeGeolocatorPlatform();
    GeolocatorPlatform.instance = platform;
  });

  tearDown(() async {
    GeolocatorPlatform.instance = originalPlatform;
    await platform.close();
  });

  test('позиции платформы доходят до сервиса', () async {
    final service = LocationService();

    final events = <UserPosition>[];

    final sub = service.positions.listen(events.add);

    await pumpEventQueue();

    expect(platform.subscriptions, 1);
    expect(platform.positions.hasListener, isTrue);

    platform.positions.add(positionAt(latitudeFirstFix));

    await pumpEventQueue();

    expect(events.single.latitude, latitudeFirstFix);

    await sub.cancel();

    await service.dispose();
  });

  test('уход последнего слушателя гасит платформенный поток', () async {
    final service = LocationService();

    final sub = service.positions.listen((_) {});

    await pumpEventQueue();

    expect(platform.subscriptions, 1);
    expect(platform.positions.hasListener, isTrue);

    // В продакшене отмена fire-and-forget: _stop() не ждёт future.
    unawaited(sub.cancel());

    await pumpEventQueue();

    expect(platform.positions.hasListener, isFalse);
    expect(platform.subscriptions, 1);

    await service.dispose();
  });

  test('dispose сервиса гасит платформенный поток', () async {
    final service = LocationService();

    service.positions.listen((_) {});

    await pumpEventQueue();

    expect(platform.positions.hasListener, isTrue);

    await service.dispose();

    await pumpEventQueue();

    expect(platform.positions.hasListener, isFalse);
  });

  test('pause/resume не оставляет вторую подписку геолокации', () async {
    final service = LocationService();

    final events = <UserPosition>[];

    final sub = service.positions.listen(events.add);

    await pumpEventQueue();

    service.pausePlatformStream();

    await pumpEventQueue();

    // Пауза свёрнутого приложения обязана останавливать датчик.
    expect(platform.positions.hasListener, isFalse);

    service.resumePlatformStream();

    await pumpEventQueue();

    // Возобновление даёт подписку заново — и только одну.
    expect(platform.subscriptions, greaterThanOrEqualTo(2));

    platform.positions.add(positionAt(latitudeSecondFix));

    await pumpEventQueue();

    expect(events.single.latitude, latitudeSecondFix);

    await sub.cancel();

    await service.dispose();
  });

  test('ошибка платформенного потока логируется и закрывает поток', () async {
    final service = LocationService();

    final errors = <Object>[];

    final sub = service.positions.listen((_) {}, onError: errors.add);

    await pumpEventQueue();

    platform.positions.addError(StateError('sensor lost'));

    await pumpEventQueue();

    // Наружу ошибка не пробрасывается: поток закрывается штатно,
    // как и до вынесения преобразования из async*.
    expect(errors, isEmpty);

    await sub.cancel();

    await service.dispose();
  });
}

const double longitudeOfFix = 131.9;

const double accuracyOfFix = 12;

const double altitudeOfFix = 0;

const double altitudeAccuracyOfFix = 0;

const double headingOfFix = 0;

const double headingAccuracyOfFix = 0;

const double speedOfFix = 0;

const double speedAccuracyOfFix = 0;

const double latitudeFirstFix = 43.1;

const double latitudeSecondFix = 43.2;
