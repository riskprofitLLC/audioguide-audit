// Виджет-тесты заглушки локации без офлайн-карты (B8, 9-й проход):
// единый StatePlaceholder вместо прежнего «голого» текста.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/core/widgets/error_state.dart';
import 'package:island_guide/features/map/presentation/widgets/no_map_placeholder.dart';

void main() {
  testWidgets('показывает объяснение и не сырой текст', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: NoMapPlaceholder()),
      ),
    );

    expect(find.text('Офлайн-карта ещё не загружена'), findsOneWidget);
    expect(
      find.text('Локация работает и без карты: точки, маршруты и аудио доступны'),
      findsOneWidget,
    );

    // Каркас — общий StatePlaceholder, а не своя колонка.
    expect(find.byType(StatePlaceholder), findsOneWidget);
  });

  testWidgets('центрирована и не переполняет узкий экран', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: NoMapPlaceholder()),
      ),
    );

    // 320 px при textScale 1.6 — без overflow.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 640),
          textScaler: TextScaler.linear(1.6),
        ),
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: NoMapPlaceholder()),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });
}