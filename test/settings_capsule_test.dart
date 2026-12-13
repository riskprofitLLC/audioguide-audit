// TASK M: шторка настроек из пятого пункта капсулы не должна
// прятать саму капсулу (жалоба владельца: «при выборе настройки
// пилюля пропадает», а при «Поиске» — нет).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:island_guide/app/navigation/navigation_shell.dart';

int _shellTabIndex(Uri uri) {
  if (uri.path.startsWith('/map')) {
    return 1;
  }

  return 0;
}

void main() {
  testWidgets('шторка настроек из капсулы: капсула кликабельна',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;

    addTearDown(tester.view.reset);

    // Мини-роутер с ДВУМЯ ветвями шелла — структура как в приложении:
    // root navigator → StatefulShellRoute → NavigationShell (Scaffold со
    // Stack и парящей капсулой) → навигаторы ветвей.
    final homeKey = GlobalKey<NavigatorState>();
    final mapKey = GlobalKey<NavigatorState>();

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) => NavigationShell(
            selectedIndex: _shellTabIndex(state.uri),
            branchContextProvider: () => navigationShell.route
                .branches[navigationShell.currentIndex]
                .navigatorKey
                .currentContext,
            child: navigationShell,
          ),
          branches: [
            StatefulShellBranch(
              navigatorKey: homeKey,
              routes: [
                GoRoute(
                  path: '/',
                  builder: (context, state) => const Scaffold(
                    body: Center(child: Text('ветка главная')),
                  ),
                ),
              ],
            ),
            StatefulShellBranch(
              navigatorKey: mapKey,
              routes: [
                GoRoute(
                  path: '/map',
                  builder: (context, state) => const Scaffold(
                    body: Center(child: Text('ветка карты')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pumpAndSettle();

    // Капсула на телефоне (<600 px) — свой ряд с ключом.
    expect(find.byKey(const ValueKey('capsule-row')), findsOneWidget);

    // Пятый пункт — «Настройки» (открывает шторку, не роут).
    await tester.tap(find.byKey(const ValueKey('capsule-destination-Настройки')));
    await tester.pumpAndSettle();

    // Шторка настроек открылась.
    expect(find.text('Настройки'), findsOneWidget);

    // TASK M/R1: капсула не просто в дереве — она КЛИКАБЕЛЬНА поверх
    // шторки: тап по «Карта» переключает ветку, а не тонет в баререре
    // модального роута.
    await tester.tap(find.byKey(const ValueKey('capsule-destination-Карта')));
    await tester.pumpAndSettle();

    expect(find.text('ветка карты'), findsOneWidget);
  });
}
