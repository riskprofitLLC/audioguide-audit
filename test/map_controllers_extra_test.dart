// Мелкие контроллеры карты: gps_status_controller.applyPermission,
// user_marker_controller.stopStaleTimer.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/gps/services/location_gateway.dart';
import 'package:island_guide/features/map/controllers/gps_status_controller.dart';
import 'package:island_guide/features/map/presentation/widgets/map_location_status_pill.dart';
import 'package:island_guide/features/map/controllers/user_marker_controller.dart';

void main() {
  group('GpsStatusController.applyPermission', () {
    test('granted после noPermission → none, статус изменился', () {
      final c = GpsStatusController();
      c.setStatus(MapLocationStatus.noPermission);
      expect(c.applyPermission(LocationPermissionStatus.granted), isTrue);
      expect(c.status, MapLocationStatus.none);
    });

    test('тот же статус → false (без изменений)', () {
      final c = GpsStatusController();
      c.setStatus(MapLocationStatus.none);
      expect(c.applyPermission(LocationPermissionStatus.granted), isFalse);
    });

    test('denied → noPermission', () {
      final c = GpsStatusController();
      expect(c.applyPermission(LocationPermissionStatus.denied), isTrue);
      expect(c.status, MapLocationStatus.noPermission);
    });

    test('serviceOff → serviceOff', () {
      final c = GpsStatusController();
      c.applyPermission(LocationPermissionStatus.serviceOff);
      expect(c.status, MapLocationStatus.serviceOff);
    });
  });

  group('UserMarkerController.stopStaleTimer', () {
    test('останавливает таймер tuскления без ошибок', () {
      fakeAsync((async) {
        final c = UserMarkerController();
        c.restartFreshnessTimers();
        c.stopStaleTimer();
        // таймер снят: по истечении staleAge ничего не происходит
        async.elapse(const Duration(seconds: 60));
        c.dispose();
      });
    });

    test('stopStaleTimer без активного таймера — no-op', () {
      final c = UserMarkerController();
      expect(() {
        c.stopStaleTimer();
        c.dispose();
      }, returnsNormally);
    });
  });
}
