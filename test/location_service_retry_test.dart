// Пути LocationService, которых нет в location_service_test:
// platformLastKnownPosition — passthrough, ensureGatewayActive будит
// мёртвую подписку при живых слушателях, _scheduleRetryIfAllowed
// останавливает ретраи при serviceOff и продолжает при unknown.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/gps/models/user_position.dart';
import 'package:island_guide/features/gps/services/location_gateway.dart';
import 'package:island_guide/features/gps/services/location_service.dart';

import 'fakes/fake_location_gateway.dart';

void main() {
  test('platformLastKnownPosition — passthrough к шлюзу', () async {
    final gateway = FakeLocationGateway();
    gateway.platformLastKnown = UserPosition(
      latitude: 36.6,
      longitude: 29.1,
      timestamp: DateTime.now(),
    );
    final service = LocationService(gateway: gateway);
    final pos = await service.platformLastKnownPosition();
    expect(pos?.latitude, 36.6);
  });

  test('platformLastKnownPosition без данных — null', () async {
    final service = LocationService(gateway: FakeLocationGateway());
    expect(await service.platformLastKnownPosition(), isNull);
  });

  test('ensureGatewayActive будит умерший поток при живых слушателях', () {
    fakeAsync((async) {
      final gateway = FakeLocationGateway();
      // поток умирает сразу после подписки
      gateway.positionsOverride = const Stream<UserPosition>.empty();
      final service = LocationService(gateway: gateway);
      final sub = service.positions.listen((_) {});
      async.elapse(const Duration(milliseconds: 50));
      final subsAfterDeath = gateway.positionsSubscriptions;
      expect(subsAfterDeath, 1);

      // ретраи при granted продолжаются сами; переключаем поток на живой
      gateway.positionsOverride = null;
      service.ensureGatewayActive();
      async.elapse(const Duration(milliseconds: 50));
      expect(gateway.positionsSubscriptions, greaterThan(subsAfterDeath));
      sub.cancel();
    });
  });

  test('ensureGatewayActive без слушателей — не будит', () {
    fakeAsync((async) {
      final gateway = FakeLocationGateway();
      final service = LocationService(gateway: gateway);
      service.ensureGatewayActive();
      async.elapse(const Duration(milliseconds: 50));
      expect(gateway.positionsSubscriptions, 0);
    });
  });

  test('ретраи останавливаются при serviceOff', () {
    fakeAsync((async) {
      final gateway = FakeLocationGateway();
      gateway.status = LocationPermissionStatus.granted;
      gateway.positionsOverride = const Stream<UserPosition>.empty();
      final service = LocationService(gateway: gateway);
      final sub = service.positions.listen((_) {});
      async.elapse(const Duration(milliseconds: 50));

      // служба выключена: ждём один цикл ретрая, потом фиксируем счётчик
      gateway.status = LocationPermissionStatus.serviceOff;
      async.elapse(const Duration(seconds: 5));
      final subsAtServiceOff = gateway.positionsSubscriptions;

      async.elapse(const Duration(seconds: 120));
      expect(gateway.positionsSubscriptions, subsAtServiceOff);
      sub.cancel();
    });
  });

  test('ретраи продолжаются при unknown (канал не ответил)', () {
    fakeAsync((async) {
      final gateway = FakeLocationGateway();
      gateway.status = LocationPermissionStatus.granted;
      gateway.positionsOverride = const Stream<UserPosition>.empty();
      final service = LocationService(gateway: gateway);
      final sub = service.positions.listen((_) {});
      async.elapse(const Duration(milliseconds: 50));

      gateway.status = LocationPermissionStatus.unknown;
      async.elapse(const Duration(seconds: 5));
      final subsAtUnknown = gateway.positionsSubscriptions;

      async.elapse(const Duration(seconds: 30));
      expect(gateway.positionsSubscriptions, greaterThan(subsAtUnknown));
      sub.cancel();
    });
  });
}
