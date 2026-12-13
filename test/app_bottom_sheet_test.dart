// Виджет-тесты единого каркаса нижних шторок (B2, 10-й проход):
// ручка, шапка с кнопкой «Закрыть» (тап-цель 44), два режима роста
// и — главное — счётчик modalSheetOpenCount: пилюля мини-плеера
// прячется на время шторки и ВСЕГДА возвращается, даже если
// showModalBottomSheet бросает синхронно (Б1, замечания Sonnet).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/overlay_tracker.dart';
import 'package:island_guide/app/theme.dart';
import 'package:island_guide/core/widgets/app_bottom_sheet.dart';

void main() {
  setUp(() {
    modalSheetOpenCount.value = 0;
  });

  testWidgets('каркас рисует ручку, заголовок и тело', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAppBottomSheet(
                  context,
                  title: 'Настройки',
                  builder: (_) => const Text('тело шторки'),
                ),
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    expect(find.text('Настройки'), findsOneWidget);
    expect(find.text('тело шторки'), findsOneWidget);
    expect(find.byType(SheetGrabHandle), findsOneWidget);
  });

  testWidgets('кнопка «Закрыть» имеет тап-цель ≥44 и закрывает шторку',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAppBottomSheet(
                  context,
                  title: 'Легенда',
                  builder: (_) => const Text('список'),
                ),
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    final close = find.byTooltip('Закрыть');

    expect(close, findsOneWidget);

    final size = tester.getSize(close);

    expect(size.height, greaterThanOrEqualTo(44));
    expect(size.width, greaterThanOrEqualTo(44));

    await tester.tap(close);
    await tester.pumpAndSettle();

    expect(find.text('Легенда'), findsNothing);
  });

  testWidgets('счётчик шторок поднят пока она открыта и снят после',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAppBottomSheet(
                  context,
                  title: 'Шторка',
                  builder: (_) => const Text('тело'),
                ),
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(modalSheetOpenCount.value, 0);

    await tester.tap(find.text('открыть'));
await tester.pumpAndSettle();

expect(modalSheetOpenCount.value,
1);

await tester.tap(find.byTooltip('Закрыть'));

await tester.pumpAndSettle();

expect(modalSheetOpenCount.value,
0);
});

  testWidgets('синхронный throw не оставляет счётчик поднятым (Б1)',
      (tester) async {
    // Контекст БЕЗ Navigator: showModalBottomSheet бросает сразу.
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(),
      ),
    );

    final bareContext = tester.element(find.byType(SizedBox));

    expect(modalSheetOpenCount.value, 0);

    expect(
      () => showAppBottomSheet(
        bareContext,
        title: 'Шторка',
        builder: (_) => const SizedBox(),
      ),
      throwsA(anything),
    );

    // Счётчик обязан вернуться в ноль — иначе пилюля мини-плеера
    // спрячется до конца сессии.
    expect(modalSheetOpenCount.value, 0);
  });

testWidgets('heightFactor даёт фиксированную долю экрана', (tester) async {
await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
Scaffold(body:
Builder(builder:
(context) =>
Center(child:
ElevatedButton(onPressed:
() =>
showAppBottomSheet(context,
title:
'Фото',
heightFactor:
0.92,
builder:
(_) =>
const Text('сетка')),
child:
const Text('открыть')))))));

await tester.tap(find.text('открыть'));

await tester.pumpAndSettle();

final sheetBox =
tester.getSize(find.byType(FractionallySizedBox));

final screen =
tester.getSize(find.byType(MaterialApp));

expect(sheetBox.height / screen.height,
closeTo(0.92,
0.01));
});

testWidgets('maxHeightFactor ограничивает авторост по содержимому',
(tester) async {
await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
Scaffold(body:
Builder(builder:
(context) =>
Center(child:
ElevatedButton(onPressed:
() =>
showAppBottomSheet(context,
title:
'Настройки',
maxHeightFactor:
0.5,
builder:
(_) =>
const SizedBox(height:
3000)),
child:
const Text('открыть')))))));

await tester.tap(find.text('открыть'));

await tester.pumpAndSettle();

final constrained =
tester.getSize(find.byType(ConstrainedBox).last);

final screen =
tester.getSize(find.byType(MaterialApp));

expect(constrained.height,
lessThanOrEqualTo(screen.height *
0.5 +
1));
});
}