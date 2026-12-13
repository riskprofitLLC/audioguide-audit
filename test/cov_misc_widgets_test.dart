// Виджет-тесты мелких файлов (COV-MISC): жизненный цикл приложения,
// миниатюра точки с битым фото, диалог с ушедшим контекстом,
// экран ошибки роутера, админ-роут /admin/methods, капсула
// «Настройки» на настоящем роутере.


import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:island_guide/app/app.dart';
import 'package:island_guide/app/router.dart';
import 'package:island_guide/core/widgets/poi_thumbnail.dart';
import 'package:island_guide/core/widgets/single_modal_dialog.dart';
import 'package:island_guide/app/overlay_tracker.dart';
import 'package:island_guide/features/admin/presentation/admin_methods_page.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/settings/presentation/settings_sheet.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  setUp(() {
    modalSheetOpenCount.value = 0;
    resetModalSurfacesForTests();
  });

  testWidgets('жизненный цикл: resumed/paused/hidden/detached не роняют приложение',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        ],
        child: const IslandGuideApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));

    // Возврат в foreground — повтор упавшей скачки пака (no-op без pending).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    // Уход в фон — сброс отложенных записей LRU-индексов (no-op без кеша).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('PoiThumbnail: битое фото показывает глиф-фолбэк',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PoiThumbnail(
            imagePath: 'assets/definitely-missing-photo.jpg',
            size: 52,
          ),
        ),
      ),
    );

    // Даём Image.asset упасть и отрисовать errorBuilder.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byIcon(LucideIcons.landmark), findsOneWidget);
  });

  testWidgets('RouterErrorScreen: кнопка «Повторить» зовёт onHome',
      (tester) async {
    var called = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: RouterErrorScreen(onHome: () => called++),
      ),
    );

    await tester.tap(find.text('Повторить'));
    expect(called, 1);
  });

  testWidgets('/admin/methods открывается в debug-сборке', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        ],
        child: const IslandGuideApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));

    AppRouter.router.go('/admin/methods');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(AdminMethodsPage), findsOneWidget);
  });

  testWidgets('капсула «Настройки» на настоящем роутере открывает шторку',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        ],
        child: const IslandGuideApp(),
      ),
    );
    AppRouter.router.go('/home');
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('capsule-destination-Настройки')));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsSheet), findsOneWidget);
  });

  testWidgets('showDialog бросает синхронно — поверхность снимается с реестра',
      (tester) async {
    // Контекст внутри голого Navigator без MaterialApp: у него нет
    // MaterialLocalizations, поэтому showDialog падает на assert'е
    // ДО показа — ветка catch с уже зарегистрированной поверхностью.
    late BuildContext captured;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            builder: (_) => Builder(
              builder: (ctx) {
                captured = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );

    expect(
      () => showSingleModalDialog<void>(
        captured,
        builder: (_) => const AlertDialog(content: Text('диалог')),
      ),
      throwsA(anything),
    );

    expect(modalSheetOpenCount.value, 0);
    expect(openModalSurfaceCount, 0);
  });
}
