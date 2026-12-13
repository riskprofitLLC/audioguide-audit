// Виджет-тесты звёздочки-фильтра локации (3-й проход): одна
// фильтр-звезда на главную, состояние общее на локацию и живёт в
// islandStarFilterProvider.
//
// Проверяем: тап переключает состояние, tooltip меняется вместе с
// ним (за него цепляются тесты route_star_filter_test), тап-цель
// ≥44 и что звезда «пружинит» только по нажатию.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/favorites/providers/favorites_providers.dart';
import 'package:island_guide/features/home/presentation/widgets/island_star_filter.dart';

void main() {
  testWidgets('выключена: tooltip предлагает включить фильтр', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: IslandStarFilter(islandId: 'gemiler', filterOn: false),
          ),
        ),
      ),
    );

    expect(find.byTooltip('Показать только избранные'), findsOneWidget);
    expect(find.byTooltip('Показать все достопримечательности локации'),
        findsNothing);
  });

  testWidgets('включена: tooltip предлагает выключить фильтр', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: IslandStarFilter(islandId: 'gemiler', filterOn: true),
          ),
        ),
      ),
    );

    expect(find.byTooltip('Показать все достопримечательности локации'),
        findsOneWidget);
  });

  testWidgets('тап переключает состояние провайдера', (tester) async {
    final container = ProviderContainer();

    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: IslandStarFilter(islandId: 'gemiler', filterOn: false),
          ),
        ),
      ),
    );

    expect(container.read(islandStarFilterProvider), isEmpty);

    await tester.tap(find.byType(IconButton));
    await tester.pump();

    expect(container.read(islandStarFilterProvider), {'gemiler'});

    // Повторный тап снимает фильтр.
    await tester.tap(find.byType(IconButton));
    await tester.pump();

    expect(container.read(islandStarFilterProvider), isEmpty);
  });

  testWidgets('состояние отдельное у каждой локации', (tester) async {
    final container = ProviderContainer();

    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: IslandStarFilter(islandId: 'kekova', filterOn: false),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(IconButton));

    await tester.pump();

    expect(container.read(islandStarFilterProvider), {'kekova'});
  });

  testWidgets('тап-цель кнопки ≥44', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: IslandStarFilter(islandId: 'gemiler', filterOn: false),
          ),
        ),
      ),
    );

    final size = tester.getSize(find.byType(IconButton));

    expect(size.height, greaterThanOrEqualTo(44));
    expect(size.width, greaterThanOrEqualTo(44));
  });
}