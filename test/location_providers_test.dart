// Провайдеры геолокации: синглтон сервиса живёт до dispose контейнера,
// на dispose платформенный GPS-поток отменяется, а позиции проходят
// через userPositionProvider без искажений.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:island_guide/features/gps/models/user_position.dart';
import 'package:island_guide/features/gps/providers/location_providers.dart';
import 'package:island_guide/features/gps/services/location_service.dart';

/// Подменная платформа geolocator: считает подписки и отмены потока,
/// позиции выдаёт вручную.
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

  Position positionAt({
    required double latitude,
    required double longitude,
    double accuracy = 12,
    double speed = 0,
    double heading = 0,
  }) {
    return Position(
      latitude: latitude,
      longitude: longitude,
      // Свежий timestamp: сервис игнорирует старые фиксы.
      timestamp: DateTime.now(),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: heading,
      headingAccuracy: 0,
      speed: speed,
      speedAccuracy: 0,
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

  test('провайдер отдаёт один и тот же экземпляр сервиса', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final first = container.read(locationServiceProvider);

    expect(first, isA<LocationService>());
    expect(container.read(locationServiceProvider), same(first));
  });

  test('без подписчиков платформенный поток не запускается', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(locationServiceProvider);

    await pumpEventQueue();

    expect(platform.subscriptions, 0);
  });

  test('позиции проходят через провайдер с маппингом полей', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final events = <UserPosition>[];

    final sub = container.listen(
      userPositionProvider,
      (_, next) => next.whenData(events.add),
      fireImmediately: true,
    );
    addTearDown(sub.close);

    await pumpEventQueue();

    expect(platform.subscriptions, 1);

    platform.positions.add(positionAt(
      latitude: 43.1,
      longitude: 131.9,
      accuracy: 8,
      speed: 1.5,
      // Ноль курса платформа не отличима от «на север» — в модели null.
      heading: 0,
    ));

    await pumpEventQueue();

    expect(events, hasLength(1));
    expect(events.single.latitude, 43.1);
    expect(events.single.longitude, 131.9);
    expect(events.single.accuracy, 8);
    expect(events.single.speed, 1.5);
    // Курс 0 означает «не измерен» — в модель уходит null.
    expect(events.single.heading, isNull);

    // Ненулевой курс проходит как есть.
    platform.positions.add(positionAt(
      latitude: 43.2,
      longitude: 131.8,
      heading: 90,
    ));

    await pumpEventQueue();

    expect(events, hasLength(2));
    expect(events.last.heading, 90);
  });

  test('dispose контейнера отменяет платформенный GPS-поток', () async {
    final container = ProviderContainer();

    final service = container.read(locationServiceProvider);

    final sub = container.listen(userPositionProvider, (_, _) {});

    await pumpEventQueue();

    expect(platform.subscriptions, 1);

    // Живая позиция до dispose: подписка точно была активна.
    platform.positions.add(positionAt(latitude: 43.3, longitude: 131.7));

    await pumpEventQueue();

    expect(service.lastKnownPosition?.latitude, 43.3);

    sub.close();

    container.dispose();

    // Отмена подписки на платформенный поток асинхронна — даём
    // событию пройти.
    await pumpEventQueue();

    // onDispose провайдера гасит платформенный поток и не перезапускает его.
    expect(platform.positions.hasListener, isFalse);
    expect(platform.subscriptions, 1);

    // Сервис уничтожен: реплей последней позиции ещё возможен,
    // но новых событий от платформы подписчики не получают.
    final late = <UserPosition>[];

    service.positions.listen(late.add);

    platform.positions.add(positionAt(latitude: 43.4, longitude: 131.6));

    await pumpEventQueue();

    expect(late.map((position) => position.latitude), isNot(contains(43.4)));
  });
}
