// Дополнительное покрытие MapPage: чип погоды и шторка прогноза,
// пилюля «К описанию», шторка легенды.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/map/presentation/pages/map_page.dart';
import 'package:island_guide/features/map/providers/map_provider.dart';
import 'package:island_guide/features/weather/models/weather.dart';
import 'package:island_guide/features/weather/providers/weather_providers.dart';

import 'support/test_database.dart';


LocationWeather _sampleWeather() => const LocationWeather(
      temperature: 24,
      feelsLike: 26,
      humidity: 60,
      precipitation: 0,
      cloudCover: 10,
      pressureMsl: 1015,
      uvIndex: 2.4,
      windSpeed: 7,
      windDirection: 275,
      windGusts: 12,
      weatherCode: 0,
      waveHeight: 0.4,
      waveDirection: 229,
      wavePeriod: 4.2,
      windWaveHeight: 0.1,
      swellWaveHeight: 0.3,
      swellWavePeriod: 3.5,
      swellWaveDirection: 228,
      seaSurfaceTemperature: 25.1,
      daily: [
        DailyWeather(
          date: '2026-10-20',
          weatherCode: 0,
          maxTemperature: 27,
          minTemperature: 19,
          precipitationProbability: 5,
          maxWindSpeed: 11,
          maxWindGusts: 14,
          dominantWindDirection: 270,
          uvIndexMax: 6,
          precipitationSum: 0,
          sunrise: '2026-10-20T07:30',
          sunset: '2026-10-20T18:45',
        ),
      ],
    );

void main() {
  initTestDatabase();

  Future<ProviderContainer> boot(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        regionMapStyleFamily('fethiye').overrideWith(
          (ref) async => '{"version":8,"sources":{},"layers":[]}',
        ),
        ...overrides,
      ],
    );

    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container.read(regionsProvider.future);
      await container.read(islandsProvider.future);
      await container.read(trailsFamily('gemiler').future);
      await container.read(poisFamily('gemiler').future);
      await container.read(islandContentProvider.future);
    });

    rootBundle.clear();

    return container;
  }

  Widget app(ProviderContainer container, {MapPage? page}) {
    final router = GoRouter(
      initialLocation: '/map',
      routes: [
        GoRoute(
          path: '/map',
          builder: (_, _) => page ??
              const MapPage(
                islandId: 'gemiler',
                lat: 36.55,
                lng: 29.07,
                zoom: 14,
              ),
        ),
        GoRoute(
          path: '/poi/:id',
          builder: (_, state) =>
              Scaffold(body: Text('POI ${state.pathParameters['id']}')),
        ),
      ],
    );

    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('чип погоды открывает шторку прогноза', (tester) async {
    clearWeatherCache();

    final container = await boot(
      tester,
      overrides: [
        // Погода подменяется целиком: цепочка провайдера висит
        // на future из чужой зоны под FakeAsync.
        locationWeatherProvider.overrideWith((ref) async => _sampleWeather()),
      ],
    );

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    final chip = find.byKey(const ValueKey('map-weather-chip'));
    expect(chip, findsOneWidget);

    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(find.text('Погода на побережье'), findsOneWidget);
  });

  testWidgets('пилюля «К описанию» ведёт на страницу точки', (tester) async {
    final container = await boot(tester);

    await tester.pumpWidget(
      app(
        container,
        page: const MapPage(
          islandId: 'gemiler',
          lat: 36.55,
          lng: 29.07,
          zoom: 14,
          highlightPoiId: 'poi-01',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('К описанию'));
    await tester.pumpAndSettle();

    expect(find.text('POI poi-01'), findsOneWidget);
  });

  testWidgets('кнопка легенды открывает шторку легенды', (tester) async {
    final container = await boot(tester);

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Легенда'));
    await tester.pumpAndSettle();

    expect(find.text('Легенда карты'), findsOneWidget);
  });
}
