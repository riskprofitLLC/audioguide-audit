// Виджет-тесты заставки (SplashPage) и каркаса инфо-шторок
// (InfoSheetScaffold).
//
// Заставка: каскад появления живёт на интервалах ОДНОГО
// контроллера (никаких Timer/Future.delayed, которые роняют
// FakeAsync), Reduce Motion показывает элементы сразу, а через
// 900 мс экран уходит на /home.
//
// InfoSheetScaffold: без scrollController высота ограничена 70%
// экрана (верх карты виден), с контроллером кап снят — размером
// правит DraggableScrollableSheet.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/core/widgets/info_sheet_scaffold.dart';
import 'package:island_guide/features/splash/presentation/splash_page.dart';

void main() {
  group('InfoSheetScaffold', () {
    testWidgets('без контроллера высота ограничена 70% экрана', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: SizedBox(
              height: 1000,
              child: InfoSheetScaffold(
                children: [Text('шторка POI')],
              ),
            ),
          ),
        ),
      );

      final constrained = tester.widget<ConstrainedBox>(
        find
            .descendant(
              of: find.byType(InfoSheetScaffold),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );

      expect(constrained.constraints.maxHeight, lessThanOrEqualTo(700));
    });

    testWidgets('с контроллером кап 70% снят', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SizedBox(
              height: 1000,
              child: InfoSheetScaffold(
                scrollController: ScrollController(),
                children: const [Text('шторка POI')],
              ),
            ),
          ),
        ),
      );

      final constrained = tester.widget<ConstrainedBox>(
        find
            .descendant(
              of: find.byType(InfoSheetScaffold),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );

      // Без ограничения — размером правит DraggableScrollableSheet.
      expect(constrained.constraints.maxHeight, double.infinity);
    });

    testWidgets('рисует ручку и содержимое', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: InfoSheetScaffold(children: [Text('тело')]),
          ),
        ),
      );

      expect(find.text('тело'), findsOneWidget);
    });
  });

  group('SplashPage', () {
    testWidgets('Reduce Motion показывает элементы сразу', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: AppTheme.light,
              home: const SplashPage(),
            ),
          ),
        ),
      );

      // Каскад выключен — элементы показаны сразу, без Opacity-обёрток
      // анимации появления.
      expect(find.text('ISLAND GUIDE'), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('через 900 мс уходит на /home', (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SplashPage()),
          GoRoute(path: '/home', builder: (_, _) => const Text('ГЛАВНАЯ')),
        ],
initialLocation:
'/',
);

await tester.pumpWidget(ProviderScope(child:
MaterialApp.router(routerConfig:
router)));

await tester.pump();

await tester.pump(const Duration(milliseconds:
950));

await tester.pump();

expect(find.text('ГЛАВНАЯ'),
findsOneWidget);
});
});
}