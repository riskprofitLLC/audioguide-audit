// Замечания Sonnet, п.2.4: нижний ряд (локации) НЕ схлопывается при
// смене региона — пока новый список грузится, ряд держит прежнюю
// высоту и прежние чипы (нетапабельные), без прыжка карты по вертикали.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/home/presentation/widgets/location_switcher.dart';

void main() {
  testWidgets('при смене региона ряд держит высоту во время loading',
      (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Стартуем с региона о двух локациях (fethiye: bay + gemiler).
    container.read(currentRegionIdProvider.notifier).state = 'fethiye';
    container.read(currentIslandIdProvider.notifier).state = 'bay';

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: LocationSwitcher()),
        ),
      ),
    );

    await tester.runAsync(() async {
      await container.read(regionLocationsProvider.future);
    });
    await tester.pump();
    await tester.pumpAndSettle();

    final railFinder = find.byType(LocationSwitcher);
    final heightBefore = tester.getSize(railFinder).height;

    expect(heightBefore, greaterThanOrEqualTo(44),
        reason: 'ряд локаций виден и занимает место до смены региона');

    // Смена региона: новый список локаций уходит в loading.
    container.read(currentRegionIdProvider.notifier).state = 'kilikia';
    await tester.pump(); // один кадр — loading ещё не завершился

    final heightDuring = tester.getSize(railFinder).height;

    expect(heightDuring, greaterThanOrEqualTo(44),
        reason: 'во время загрузки нового региона ряд НЕ схлопывается '
            '(прежние чипы держат место, нетапабельные)');

    await tester.pumpAndSettle();

    final heightAfter = tester.getSize(railFinder).height;

    expect(heightAfter, greaterThanOrEqualTo(44),
        reason: 'после смены региона ряд снова виден (3 локации Киликии)');
  });
}
