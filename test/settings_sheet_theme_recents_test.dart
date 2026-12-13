// В шторке настроек: выбор темы меняет themeModeProvider (персистится),
// «Очистить историю» чистит recentItemsProvider.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/settings/presentation/settings_sheet.dart';
import 'package:island_guide/features/settings/providers/settings_providers.dart';
import 'package:island_guide/l10n/app_localizations.dart';
import 'package:island_guide/l10n/l10n.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  Future<ProviderContainer> scope(WidgetTester tester) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => showSettingsSheet(context),
                  child: const Text('Открыть настройки'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Открыть настройки'));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('тап по «Тёмная» меняет тему на dark', (tester) async {
    final container = await scope(tester);
    final l10n = appL10n(tester.element(find.byType(MaterialApp)));

    expect(container.read(themeModeProvider), isNot(ThemeMode.dark));
    // ADD-TURKISH: карточка языков выросла до трёх пунктов — тема
    // уезжает ниже сгиба, доводим её до видимой области перед тапом.
    await tester.ensureVisible(find.text(l10n.themeDark));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.themeDark));
    await tester.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.dark);
  });

  testWidgets('«Очистить историю» чистит recentItemsProvider', (tester) async {
    final container = await scope(tester);
    final l10n = appL10n(tester.element(find.byType(MaterialApp)));

    container.read(recentItemsProvider.notifier).push('poi:gemiler:poi-01');
    expect(container.read(recentItemsProvider), isNotEmpty);

    await tester.ensureVisible(find.text(l10n.clearRecents));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.clearRecents));
    await tester.pumpAndSettle();
    expect(container.read(recentItemsProvider), isEmpty);
  });
}
