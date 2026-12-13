// Регрессия deep link ?lang= на старте web: redirect роутера выполняется
// во время build, поэтому hook приложения обязан применять язык
// отложенно (post-frame) — иначе запись в Notifier.state из redirect
// роняет маршрут в errorBuilder («Страница не найдена»).
//
// Отдельный файл: rootBundle.loadString под FakeAsync надёжен только в
// первом контент-тесте файла (см. AGENTS.md, Testing).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/app.dart';
import 'package:island_guide/app/router.dart';
import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  testWidgets('onLangParam применяет язык отложенно, после кадра', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
      ],
    );
    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container.read(regionsProvider.future);
      await container.read(islandsProvider.future);
      for (final id in kLocationIds) {
        await container.read(trailsFamily(id).future);
        await container.read(poisFamily(id).future);
      }
    });

    rootBundle.clear();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const IslandGuideApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));

    final before = container.read(localeProvider);
    expect(before, isNot(const Locale('en')));

    // Hook, который ставит _IslandGuideAppState.initState.
    AppRouter.onLangParam?.call('en');

    // До конца кадра язык НЕ меняется (защита от state-во-время-build).
    expect(container.read(localeProvider), before);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(container.read(localeProvider), const Locale('en'));
    // Маршрут не упал в errorBuilder.
    expect(find.text('Страница не найдена'), findsNothing);
    expect(find.text('Page not found'), findsNothing);
  });
}
