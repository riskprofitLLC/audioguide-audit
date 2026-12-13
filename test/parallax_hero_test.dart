// Виджет-тесты параллакс-героя страницы POI: контент «плывёт»
// медленнее списка, при оттяжке не появляется щель, скрим сверху
// не перехватывает жесты, нижние углы скруглены капсулой.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/poi/presentation/pages/poi_detail_page.dart';

/// Уникальный цвет ребёнка — отличаем его от служебных ColoredBox.
const Color _heroFill = Color(0xFF123456);

void main() {
  testWidgets('рисует ребёнка в клипе со скруглённым низом', (tester) async {
    final offset = ValueNotifier<double>(0);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ParallaxHero(
            scrollOffset: offset,
            child: const ColoredBox(color: _heroFill),
          ),
        ),
      ),
    );

    // ClipRRect может быть и вMaterial-обёртке — берём ближайшего
    // предка героя.
    expect(
      find.ancestor(
        of: find.byType(OverflowBox),
        matching: find.byType(ClipRRect),
      ),
      findsWidgets,
    );
    // Наш ребёнок — красный ColoredBox (есть и служебные).
    expect(
      find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == const Color(0xFF123456),
      ),
      findsOneWidget,
    );

    final clip = tester.widget<ClipRRect>(
      find
          .ancestor(
            of: find.byType(OverflowBox),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    final radius = clip.borderRadius as BorderRadius;

    expect(radius.bottomLeft, const Radius.circular(AppRadius.capsule));
  });

  testWidgets('скрим сверху не перехватывает жесты', (tester) async {
    final offset = ValueNotifier<double>(0);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ParallaxHero(
            scrollOffset: offset,
            child: const ColoredBox(color: _heroFill),
          ),
        ),
      ),
    );

    // Плавающие кнопки поверх героя обязаны получать тапы.
    expect(
      find.descendant(of: find.byType(Positioned), matching: find.byType(IgnorePointer)),
      findsOneWidget,
    );
  });

  testWidgets('прокрутка сдвигает контент вниз и не даёт щели', (tester) async {
    final offset = ValueNotifier<double>(0);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ParallaxHero(
            scrollOffset: offset,
            child: const SizedBox.expand(
              child: ColoredBox(color: _heroFill),
            ),
          ),
        ),
      ),
    );

    double translateY() {
      final transform = tester.widget<Transform>(
        find.ancestor(of: find.byType(OverflowBox), matching: find.byType(Transform)),
      );

      return transform.transform.getTranslation()[1];
    }

    // В покое — середина внутреннего блока.
final rest =
translateY();

offset.value =
100;

await tester.pump();

final scrolled =
translateY();

// Контент уезжает ВНИЗ (положительный сдвиг), но не дальше нуля.
expect(scrolled,
greaterThanOrEqualTo(rest));

expect(scrolled,
lessThanOrEqualTo(0));

// Отрицательная прокрутка (оттяжка) зажимается нижней границей.
offset.value =
-500;

await tester.pump();

expect(translateY(),
lessThanOrEqualTo(scrolled));
});

testWidgets('overscroll задаёт запас по высоте', (tester) async {
final offset =
ValueNotifier<double>(0);

await tester.pumpWidget(MaterialApp(theme:
AppTheme.light, home:
Scaffold(body:
ParallaxHero(scrollOffset:
offset,
height:
300,
overscroll:
60,
child:
const SizedBox.expand()))));

final overflow =
tester.widget<OverflowBox>(find.byType(OverflowBox));

expect(overflow.minHeight,
360);
expect(overflow.maxHeight,
360);
});
}