// N18 аудита #3: eyebrow над картой главной («море · страна») в EN-режиме
// — «MEDITERRANEAN SEA · TURKEY», а не русские «СРЕДИЗЕМНОЕ МОРЕ · ТУРЦИЯ».
// Страна приходит из манифеста контента русским литералом и маппится
// через countryL10n в ARB.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/home/presentation/home_page.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';
import 'package:island_guide/l10n/app_localizations.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  testWidgets('en: eyebrow карты — «MEDITERRANEAN SEA · TURKEY»', (tester) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
      ],
    );
    addTearDown(container.dispose);

    // Контент локации сием в реальной зоне (паттерн tree_navigation_test).
    await tester.runAsync(() async {
      await container.read(regionsProvider.future);
      await container.read(islandsProvider.future);
      await container.read(trailsFamily('gemiler').future);
      await container.read(poisFamily('gemiler').future);
    });
    rootBundle.clear();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: kSupportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: HomePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MEDITERRANEAN SEA · TURKEY'), findsOneWidget);
    expect(find.textContaining('СРЕДИЗЕМНОЕ МОРЕ'), findsNothing);
    expect(find.textContaining('ТУРЦИЯ'), findsNothing);
  });
}
