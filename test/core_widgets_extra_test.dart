// Виджет-тесты базовых виджетов дизайн-системы, у которых не было
// прямых тестов: AppCard (плоский лист атласа), Entrance
// (одноразовое появление + Reduce Motion) и SheetGrabHandle.
//
// Проверяем контракты, на которые опираются экраны: карточка
// плоская и с hairline-рамкой, отклик на тап живёт ВНУТРИ Material,
// Entrance не перезапускается при перестройке и выключается
// Reduce Motion.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/core/widgets/app_card.dart';
import 'package:island_guide/core/widgets/app_bottom_sheet.dart';
import 'package:island_guide/core/widgets/entrance.dart';

void main() {
  group('AppCard', () {
    testWidgets('плоский лист с hairline-рамкой (редизайн «Атлас»)',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: AppCard(child: Text(' inside')),
          ),
        ),
      );

      // Material САМОЙ карточки (не скаффолда).
      final material = tester.widget<Material>(
        find.descendant(
          of: find.byType(AppCard),
          matching: find.byType(Material),
        ),
      );

      // Тени нет — карточки плоские.
      expect(material.elevation, 0);

      // Фон — роль палитры, а не светлый хардкод.
      expect(material.color, AppPalette.light.surfaceRaised);

      // Рамка волосяная.
      final decorated = tester.widget<DecoratedBox>(
        find.byType(DecoratedBox).last,
      );
      final border = (decorated.decoration as BoxDecoration).border!;

      // Волосяная рамка: 1 px у Border.all.
      expect(border.top.width, 1);
    });

    testWidgets('тап зовёт колбэк', (tester) async {
      var taps = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: AppCard(onTap: () => taps += 1, child: const Text('x')),
          ),
        ),
      );

      await tester.tap(find.byType(AppCard));
      await tester.pump();

      expect(taps, 1);
    });

    testWidgets('без onTap InkWell не перехватывает жесты', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: AppCard(child: Text('x'))),
        ),
      );

      final ink = tester.widget<InkWell>(find.byType(InkWell));

      expect(ink.onTap, isNull);
    });

    testWidgets('тёмная тема даёт тёмный лист', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AppCard(child: Text('x'))),
        ),
      );

      final material = tester.widget<Material>(
        find.descendant(
          of: find.byType(AppCard),
          matching: find.byType(Material),
        ),
);

expect(material.color,
AppPalette.dark.surfaceRaised);
});
});

group('Entrance', () {
testWidgets('после анимации ребёнок полностью виден', (tester) async {
await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
const Scaffold(body:
Entrance(child:
Text('привет')))));

await tester.pumpAndSettle();

final opacity = tester.widget<Opacity>(find.byType(Opacity));

expect(opacity.opacity, 1);
});

testWidgets('Reduce Motion рисует ребёнка сразу', (tester) async {
await tester.pumpWidget(MediaQuery(data:
const MediaQueryData(disableAnimations:
true), child:
MaterialApp(theme:
AppTheme.light, home:
const Scaffold(body:
Entrance(child:
Text('привет'))))));

// Никакой анимации — ребёнок отдан как есть.
expect(find.byType(Opacity), findsNothing);
expect(find.text('привет'), findsOneWidget);
});

testWidgets('enabled=false тоже без анимации', (tester) async {
await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
const Scaffold(body:
Entrance(enabled:
false, child:
Text('тут')))));

expect(find.byType(Opacity), findsNothing);
expect(find.text('тут'), findsOneWidget);
});

testWidgets('перестройка родителя не перезапускает появление', (tester) async {
await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
const Scaffold(body:
Entrance(child:
Text('раз')))));

await tester.pump(const Duration(milliseconds:
50));

final before =
tester.widget<Opacity>(find.byType(Opacity)).opacity;

// Перестройка тем же ребёнком — State живёт.
await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
const Scaffold(body:
Entrance(child:
Text('раз')))));

final after =
tester.widget<Opacity>(find.byType(Opacity)).opacity;

expect(after,
greaterThanOrEqualTo(before));
});
});

group('SheetGrabHandle', () {
testWidgets('ручка шторки рисуется и имеет тап-нейтральный размер',
(tester) async {
await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
const Scaffold(body:
Center(child:
SheetGrabHandle()))));

// Ручка — внутренняя коробка 40×4 (Padding добавляет вертикаль).
final handle =
tester.getSize(find.descendant(
of:
find.byType(SheetGrabHandle),
matching:
find.byType(SizedBox),
));

expect(handle.width,
40);
expect(handle.height,
4);
});
});
}