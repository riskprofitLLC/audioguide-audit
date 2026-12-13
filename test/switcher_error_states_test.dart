// Виджет-тесты переключателей региона и локации на главной
// (C11, promts/sonnet.md): ошибка каталога НЕ молчит — вместо
// необъяснимого отсутствия чипов показывается существующий
// StatePlaceholder. Плюс обычное состояние: лента чипов и
// переключение выбора.
//
// Провайдеры каталога подменяются override'ами — контент не сием,
// поэтому тест не зависит от rootBundle.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/core/widgets/error_state.dart';
import 'package:island_guide/features/content/models/manifest.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/home/presentation/widgets/location_switcher.dart';
import 'package:island_guide/features/home/presentation/widgets/region_switcher.dart';

Manifest _manifest(String id, String name) {
  return Manifest(
    id: id,
    name: name,
    country: 'Турция',
    version: 1,
    language: 'ru',
    map: '',
    trails: '',
    poi: '',
    audio: '',
    images: '',
  );
}

void main() {
  testWidgets('RegionSwitcher: ошибка каталога показывает StatePlaceholder',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          regionsProvider.overrideWith(
            (ref) => Future.error(StateError('нет манифестов')),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: Center(child: RegionSwitcher())),
        ),
      ),
    );

    await tester.pump();

    expect(find.byType(StatePlaceholder), findsOneWidget);
    expect(find.text('Регионы недоступны'), findsOneWidget);

    // Чипов при этом нет — лента не построена.
    expect(find.text('Залив Фетхие'), findsNothing);
  });

  testWidgets('RegionSwitcher: данные каталога рисуют ленту чипов',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          regionsProvider.overrideWith(
            (ref) async => [
              _manifest('fethiye', 'Залив Фетхие'),
              _manifest('lykia', 'Ликия'),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: Center(child: RegionSwitcher())),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Залив Фетхие'), findsOneWidget);
    expect(find.text('Ликия'), findsOneWidget);
    expect(find.byType(StatePlaceholder), findsNothing);
  });

  testWidgets('RegionSwitcher: один регион — лента не нужна', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          regionsProvider.overrideWith(
            (ref) async => [_manifest('fethiye', 'Залив Фетхие')],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: Center(child: RegionSwitcher())),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Переключать нечего — экран не засоряется.
    expect(find.text('Залив Фетхие'), findsNothing);
    expect(find.byType(StatePlaceholder), findsNothing);
  });

  testWidgets('LocationSwitcher: ошибка каталога показывает StatePlaceholder',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          regionLocationsProvider.overrideWith(
            (ref) => Future.error(StateError('нет локаций')),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: Center(child: LocationSwitcher())),
        ),
      ),
    );

    await tester.pump();

    expect(find.byType(StatePlaceholder), findsOneWidget);
    expect(find.text('Локации недоступны'), findsOneWidget);
  });

  testWidgets('LocationSwitcher: тап по локации переключает текущую',
      (tester) async {
    // Зонд показывает текущую локацию — проверяем, что тап по чипу
    // меняет состояние, а не только подсветку.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          regionLocationsProvider.overrideWith(
            (ref) async => [
              _manifest('bay', 'Бухта'),
              _manifest('gemiler', 'Гемилер'),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Column(
              children: [
                const LocationSwitcher(),
                Consumer(
                  builder: (context, ref, _) => Text(
                    'current=${ref.watch(currentIslandIdProvider)}',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('current=bay'), findsOneWidget);

    await tester.tap(find.text('Гемилер'));

    await tester.pumpAndSettle();

    expect(find.text('current=gemiler'), findsOneWidget);
  });
}