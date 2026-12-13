// Роутер: redirect-ветки — /search → /map?search=1, битый URL → /home,
// deep link ?lang= дёргает AppRouter.onLangParam, админ-роуты в debug
// (kAdminEnabled) с санитизацией ?island=.

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:island_guide/app/app.dart';
import 'package:island_guide/app/router.dart';
import 'package:island_guide/features/admin/presentation/admin_gate.dart';
import 'package:island_guide/features/admin/providers/admin_providers.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';

import 'support/test_database.dart';

ProviderScope appScope() {
  return ProviderScope(
    overrides: [
      currentIslandIdProvider.overrideWith((_) => 'gemiler'),
    ],
    child: const IslandGuideApp(),
  );
}

String currentPath() =>
    AppRouter.router.routerDelegate.currentConfiguration.uri.toString();

void main() {
  initTestDatabase();

  testWidgets('/search редиректится в /map?search=1', (tester) async {
    await tester.pumpWidget(appScope());
    await tester.pump(const Duration(milliseconds: 1200));

    AppRouter.router.go('/search');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(currentPath(), '/map?search=1');
  });

  testWidgets('несуществующий URL молча ведёт на /home', (tester) async {
    await tester.pumpWidget(appScope());
    await tester.pump(const Duration(milliseconds: 1200));

    AppRouter.router.go('/definitely-not-a-route-xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(currentPath(), '/home');
  });

  testWidgets('?lang= дёргает onLangParam с сырым значением (мусор тоже)', (tester) async {
    await tester.pumpWidget(appScope());
    await tester.pump(const Duration(milliseconds: 1200));

    final seen = <String>[];
    AppRouter.onLangParam = seen.add;
    addTearDown(() => AppRouter.onLangParam = null);

    AppRouter.router.go('/home?lang=en');
    await tester.pump();
    AppRouter.router.go('/map?lang=xx-garbage');
    await tester.pump();

    expect(seen, contains('en'));
    expect(seen, contains('xx-garbage'));
  });

  group('админ-роуты (debug: kAdminEnabled = true)', () {
    test('kAdminEnabled включён в тестовой сборке', () {
      expect(kAdminEnabled, isTrue);
    });

    testWidgets('/admin рендерит AdminGate', (tester) async {
      await tester.pumpWidget(appScope());
      await tester.pump(const Duration(milliseconds: 1200));

      AppRouter.router.go('/admin');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(currentPath(), '/admin');
      expect(find.byType(AdminGate), findsOneWidget);
    });

    testWidgets('/admin/login рендерит AdminGate', (tester) async {
      await tester.pumpWidget(appScope());
      await tester.pump(const Duration(milliseconds: 1200));

      AppRouter.router.go('/admin/login');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(currentPath(), '/admin/login');
      expect(find.byType(AdminGate), findsOneWidget);
    });

    testWidgets('/admin/poi/:id с мусорным island → islandId санитизирован в null', (tester) async {
      await tester.pumpWidget(appScope());
      await tester.pump(const Duration(milliseconds: 1200));

      AppRouter.router.go('/admin/poi/poi-01?island=karacaoren-removed');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final gate = tester.widget<AdminGate>(find.byType(AdminGate));
      expect(gate.poiId, 'poi-01');
      expect(gate.islandId, isNull, reason: ' karacaoren удалён из каталога → null');
    });

    testWidgets('/admin/poi/:id с валидным island проходит как есть', (tester) async {
      await tester.pumpWidget(appScope());
      await tester.pump(const Duration(milliseconds: 1200));

      AppRouter.router.go('/admin/poi/poi-02?island=gemiler');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final gate = tester.widget<AdminGate>(find.byType(AdminGate));
      expect(gate.islandId, 'gemiler');
      expect(gate.poiId, 'poi-02');
    });
  });
}
