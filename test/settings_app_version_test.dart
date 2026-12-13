// Версия приложения — в настройках, стандарт РОВНО ИЗ ДВУХ ЦИФР
// (решение владельца): «1.0», см. AppConstants.appVersion. На
// главной странице издание больше не показывается.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/constants/app_constants.dart';
import 'package:island_guide/features/settings/presentation/settings_sheet.dart';

void main() {
  test('версия приложения — две цифры, «1.0»', () {
    expect(
      AppConstants.appVersion,
      matches(RegExp(r'^\d+\.\d+$')),
      reason: 'стандарт версии — ровно две цифры через точку',
    );

    expect(AppConstants.appVersion, '1.0');
  });

  testWidgets('шторка настроек показывает версию приложения',
      (tester) async {
    final container = ProviderContainer();

    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => showSettingsSheet(context),
                child: const Text('Открыть настройки'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Открыть настройки'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsSheet), findsOneWidget);

    await tester.ensureVisible(find.textContaining('Версия приложения'));
    await tester.pumpAndSettle();

    expect(
      find.text('Версия приложения — ${AppConstants.appVersion}'),
      findsOneWidget,
      reason: 'версия издания переехала с главной в настройки',
    );
  });
}