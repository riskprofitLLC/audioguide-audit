// Регрессия гонки оверлеев карты при быстрой смене языка контента
// (TASK MAP-LANG-SWITCH-RACE).
//
// Смена языка перечитывает точки и пересобирает оверлеи. Две инвалидации
// ПОДРЯД (без pump между) — ровно сценарий владельца: `#/home?lang=ru`
// после деплоя, быстрое ru↔en, уход на `/map?poi=` и обратно. Раньше
// вторая пересборка вклинивалась между addSource и addLayer первой —
// в консоли прода три ошибки maplibre («cannot be removed while layer
// poi-balls is using it», «poi-highlight-halo/pulse: source not found»).
//
// Файл отдельный (первый контент-тест в файле): rootBundle под FakeAsync
// надёжен только в первом тесте, см. AGENTS.md.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'package:island_guide/features/content/models/manifest.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/gps/providers/location_providers.dart';
import 'package:island_guide/features/gps/services/location_gateway.dart';
import 'package:island_guide/features/gps/services/location_service.dart';
import 'package:island_guide/features/map/presentation/widgets/map_widget.dart';
import 'package:island_guide/features/map/providers/map_provider.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';

import 'fakes/fake_location_gateway.dart';

void main() {
  testWidgets(
    'быстрая смена языка не ломает карту и не роняет исключений',
    (tester) async {
      final gateway = FakeLocationGateway()
        ..status = LocationPermissionStatus.denied;

      addTearDown(gateway.dispose);

      final container = ProviderContainer(
        overrides: [
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
          locationServiceProvider.overrideWith((ref) {
            final service = LocationService(gateway: gateway);
            ref.onDispose(service.dispose);
            return service;
          }),
          islandManifestFamily('gemiler').overrideWith(
            (ref) async => _manifest(),
          ),
          regionMapStyleFamily('fethiye').overrideWith(
            (ref) async => '{"version":8,"sources":{},"layers":[]}',
          ),
        ],
      );

      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: MapWidget(
                islandId: 'gemiler',
                initialCameraPosition: CameraPosition(
                  target: LatLng(36.5548, 29.0658),
                  zoom: 12,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(MapWidget), findsOneWidget);

      final mapState = tester.state<MapWidgetState>(find.byType(MapWidget));
      final resetsBefore = mapState.debugOverlayResetCount;

      // Две инвалидации языка ПОДРЯД, без pump между ними: именно так
      // выглядит быстрое ru↔en из настроек или deep-link ?lang=.
      final locale = container.read(localeProvider.notifier);

      locale.setLocale(const Locale('en'));

      locale.setLocale(const Locale('ru'));

      // Ни одного исключения в синхронной фазе.
      expect(tester.takeException(), isNull);

      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // Карта жива, состояние языка consistent.
      expect(container.read(localeProvider), const Locale('ru'));

      expect(find.byType(MapWidget), findsOneWidget);

      // Оверлеи реально пересобирались на смену языка (а не молча
      // пропустили её): счётчик сбросов вырос.
      expect(
        mapState.debugOverlayResetCount,
        greaterThan(resetsBefore),
        reason: 'смена языка должна инициировать пересборку оверлеев',
      );

      // Обратная пара — тоже без pump между инвалидациями.
      final resetsBeforeSecond = mapState.debugOverlayResetCount;

      locale.setLocale(const Locale('en'));

      locale.setLocale(const Locale('ru'));

      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      expect(find.byType(MapWidget), findsOneWidget);
      expect(
        mapState.debugOverlayResetCount,
        greaterThan(resetsBeforeSecond),
        reason: 'вторая пара переключений тоже пересобирает оверлеи',
      );
    },
  );
}

/// Минимальный манифест Гемилера для теста (без чтения ассетов).
Manifest _manifest() {
  return const Manifest(
    id: 'gemiler',
    name: 'Гемилер',
    version: 1,
    language: 'ru',
    map: '',
    trails: '',
    poi: '',
    audio: 'audio',
    images: 'images',
  );
}