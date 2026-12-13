// Web-специфика шлюза геолокации, не покрытая geolocator_gateway_test.dart:
// пустой поток serviceStatusChanges на web и прочая ошибка зонда.
// Остальные web-кейсы (isSecureContext, insecureContext, зонд,
// needsPermissionRequest) живут в geolocator_gateway_test.dart.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/gps/services/geolocator_gateway.dart';
import 'package:island_guide/features/gps/services/location_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      (call) async => switch (call.method) {
        'isLocationServiceEnabled' => true,
        'checkPermission' => 0, // denied — web-зонд всё равно решает
        _ => null,
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      null,
    );
  });

  group('serviceStatusChanges', () {
    test('на web — пустой поток', () async {
      final gw = GeolocatorGateway(isWeb: true);
      expect(await gw.serviceStatusChanges.isEmpty, isTrue);
    });
  });

  group('web-зонд: прочая ошибка', () {
    test('неизвестная ошибка → granted (права есть, фикс не пришёл)', () async {
      final gw = GeolocatorGateway(isWeb: true, secureContext: true);
      final status = await gw.ensurePermission(
        webPositionProbe: () async {
          throw StateError('boom');
        },
      );
      expect(status, LocationPermissionStatus.granted);
    });
  });
}
