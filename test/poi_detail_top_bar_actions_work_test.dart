// Действия точки живут ТОЛЬКО в верхней выпадающей строке
// (StickyAppBar): ряд над аудиоплеером удалён по решению владельца.
//
// Отдельный файл с собственным сидингом gemiler: контент-тест
// грузит poi.json, такие тесты надёжны только первыми в файле
// (rootBundle.clear, см. AGENTS.md «Testing»).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:island_guide/app/overlay_tracker.dart';
import 'package:island_guide/core/constants/app_constants.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/favorites/providers/favorites_providers.dart';
import 'package:island_guide/features/poi/presentation/pages/poi_detail_page.dart';
import 'package:island_guide/features/weather/models/weather.dart';
import 'package:island_guide/features/weather/providers/weather_providers.dart';
import 'package:island_guide/features/weather/services/weather_gateway.dart';

import 'support/test_database.dart';

/// Шлюз без сети: погода — онлайн-обогащение, офлайн-ответ null.
class _NullWeatherGateway implements WeatherGateway {
  @override
  Future<LocationWeather?> fetch(double latitude, double longitude) async {
    return null;
  }
}

void main() {
  initTestDatabase();

  testWidgets(
      'каждое из пяти действий верхней строки работает: погода, '
      'избранное, QR, отправка, поиск',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        weatherGatewayProvider.overrideWithValue(_NullWeatherGateway()),
      ],
    );

    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container.read(poisFamily('gemiler').future);
    });

    rootBundle.clear();

    // «Отправить» уходит в системный шеринг через метод-канал
    // share_plus — мокируем канал и проверяем содержимое.
    final shareCalls = <MethodCall>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shareCalls.add(call);

        return null;
      },
    );

    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      );
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const PoiDetailPage(
            poiId: 'poi-06',
            islandId: 'gemiler',
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Разворачиваем верхнюю строку.
    await tester.drag(
      find.byType(ListView).first,
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();

    // 1. Погода — шторка прогноза по координатам точки.
    expect(modalSheetOpenCount.value, 0);

    await tester.tap(find.byTooltip('Погода в этом месте'));
    await tester.pumpAndSettle();

    expect(find.text('Погода в этом месте'), findsOneWidget);
    expect(modalSheetOpenCount.value, 1);

    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();

    expect(modalSheetOpenCount.value, 0);

    // 2. Избранное — точка уходит в избранное того же ключа.
    expect(
      container.read(favoritesControllerProvider),
      isNot(contains('gemiler/poi-06')),
    );

    await tester.tap(find.byTooltip('В избранное'));
    await tester.pumpAndSettle();

    expect(
      container.read(favoritesControllerProvider),
      contains('gemiler/poi-06'),
    );

    // 3. QR-код — шторка с кодом страницы ЭТОЙ точки.
    await tester.tap(find.byTooltip('QR-код точки'));
    await tester.pumpAndSettle();

    expect(find.text('QR-код точки'), findsOneWidget);
    expect(
      find.textContaining(
        '${AppConstants.webAppUrl}/#/poi/poi-06?island=gemiler',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();

    // 4. Отправить — системный шеринг со ссылкой на точку.
    await tester.tap(find.byTooltip('Поделиться'));
    await tester.pumpAndSettle();

    expect(shareCalls, isNotEmpty);
    expect(
      shareCalls.last.method,
      'share',
    );
    expect(
      shareCalls.last.arguments.toString(),
      contains('${AppConstants.webAppUrl}/#/poi/poi-06?island=gemiler'),
    );

    // 5. Поиск — шторка навигации по проекту.
    await tester.tap(find.byTooltip('Навигация по проекту'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Закрыть'), findsOneWidget);

    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
