// COV-MISC: подсказки геолокации (permission_snack_bar) и
// notice языкового пака (language_pack_notice) — ветки статусов.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/presentation/widgets/permission_snack_bar.dart';
import 'package:island_guide/features/settings/presentation/widgets/language_pack_notice.dart';
import 'package:island_guide/features/settings/providers/language_pack_provider.dart';
import 'package:island_guide/features/gps/services/location_gateway.dart';
import 'package:island_guide/l10n/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('ru'));

  Future<void> pumpHost(WidgetTester tester, void Function(BuildContext) action) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => action(context),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('unknown: снекбар с «Повторить», тап зовёт onRetry',
      (tester) async {
    var retried = 0;

    await pumpHost(
      tester,
      (context) => showLocationPermissionHint(
        context,
        LocationPermissionStatus.unknown,
        onRetry: () => retried++,
      ),
    );

    expect(find.text(l10n.geoCheckFailed), findsOneWidget);

    await tester.tap(find.text(l10n.retry));
    expect(retried, 1);
  });

  testWidgets('unknown без onRetry: кнопки «Повторить» нет', (tester) async {
    await pumpHost(
      tester,
      (context) => showLocationPermissionHint(
        context,
        LocationPermissionStatus.unknown,
      ),
    );

    expect(find.text(l10n.geoCheckFailed), findsOneWidget);
    expect(find.text(l10n.retry), findsNothing);
  });

  testWidgets('denied: снекбар с «Повторить», тап зовёт onRetry',
      (tester) async {
    var retried = 0;

    await pumpHost(
      tester,
      (context) => showLocationPermissionHint(
        context,
        LocationPermissionStatus.denied,
        onRetry: () => retried++,
      ),
    );

    expect(find.text(l10n.geoNoAccess), findsOneWidget);

    await tester.tap(find.text(l10n.retry));
    expect(retried, 1);
  });

  testWidgets('granted: ничего не показывается', (tester) async {
    await pumpHost(
      tester,
      (context) => showLocationPermissionHint(
        context,
        LocationPermissionStatus.granted,
      ),
    );

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('web-шторка: insecure показывает текст про небезопасный адрес',
      (tester) async {
    await pumpHost(
      tester,
      (context) => showWebLocationHelpSheet(context, insecure: true),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.webHelpInsecure), findsOneWidget);
  });

  testWidgets('web-шторка: promptPending показывает кнопку запроса',
      (tester) async {
    var retried = 0;

    await pumpHost(
      tester,
      (context) => showWebLocationHelpSheet(
        context,
        promptPending: true,
        onRetry: () => retried++,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.webHelpPromptPending), findsOneWidget);

    await tester.tap(find.text(l10n.webHelpAsk));
    expect(retried, 1);
  });

  testWidgets('шторка автогида без точности — общий текст про грубый сигнал',
      (tester) async {
    await pumpHost(
      tester,
      (context) => showAutoguideAccuracyHelpSheet(context),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.autoguideHelpGpsRough), findsOneWidget);
  });

  testWidgets('шторка автогида с точностью — текст с метрами',
      (tester) async {
    await pumpHost(
      tester,
      (context) => showAutoguideAccuracyHelpSheet(context, accuracyMeters: 250),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('250'), findsOneWidget);
  });

  group('LanguagePackNotice', () {
    Widget notice({
      required Locale pending,
      required LanguagePackStatus status,
    }) {
      final container = ProviderContainer(
        overrides: [
          languagePackStatusProvider
              .overrideWith((ref, locale) => status),
        ],
      );
      addTearDown(container.dispose);
      container.read(pendingLocaleProvider.notifier).state = pending;

      return UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: LanguagePackNotice()),
        ),
      );
    }

    testWidgets('stale: «Обновить» и текст про обновлённый пак (tr)',
        (tester) async {
      await tester.pumpWidget(
        notice(
          pending: const Locale('tr'),
          status: const LanguagePackFailed(stale: true),
        ),
      );

      expect(find.text(l10n.langPackStaleMessage(l10n.languageTr)),
          findsOneWidget);
      expect(find.text(l10n.refresh), findsOneWidget);
    });

    testWidgets('offline: текст про отсутствие сети (неизвестная локаль → ru)',
        (tester) async {
      await tester.pumpWidget(
        notice(
          pending: const Locale('fr'),
          status: const LanguagePackFailed(offline: true),
        ),
      );

      expect(find.text(l10n.langPackOfflineMessage(l10n.languageRu)),
          findsOneWidget);
      expect(find.text(l10n.retry), findsOneWidget);
    });

    testWidgets('обычная ошибка: текст про соединение (en)', (tester) async {
      await tester.pumpWidget(
        notice(
          pending: const Locale('en'),
          status: const LanguagePackFailed(),
        ),
      );

      expect(find.text(l10n.langPackErrorMessage(l10n.languageEn)),
          findsOneWidget);
      expect(find.text(l10n.retry), findsOneWidget);
    });
  });
}
