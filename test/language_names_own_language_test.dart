// Название языка в настройках — всегда на своём языке (требование
// владельца): при активном английском интерфейсе пункт русского языка
// показывает «Русский», а не «Russian». Эндонимы не локализуются.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/settings/presentation/settings_sheet.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';
import 'package:island_guide/features/settings/services/app_settings.dart';
import 'package:island_guide/l10n/app_localizations.dart';

void main() {
  group('эндонимы языков не зависят от активной локали', () {
    test('ru-интерфейс: Русский / English', () {
      final l10n = lookupAppLocalizations(const Locale('ru'));

      expect(l10n.languageRu, 'Русский');
      expect(l10n.languageEn, 'English');
    });

    test('en-интерфейс: Русский / English', () {
      final l10n = lookupAppLocalizations(const Locale('en'));

      expect(l10n.languageRu, 'Русский');
      expect(l10n.languageEn, 'English');
    });

    // V1 audit-ui: в турецкой локали названия — эндонимы, не транслитерация
    // («Rusça» / «İngilizce» владелец видит вместо «Русский» / «English»).
    test('tr-интерфейс: Русский / English / Türkçe', () {
      final l10n = lookupAppLocalizations(const Locale('tr'));

      expect(l10n.languageRu, 'Русский');
      expect(l10n.languageEn, 'English');
      expect(l10n.languageTr, 'Türkçe');
      expect(l10n.languageDe, 'Deutsch');
    });

    test('de-интерфейс: Русский / English / Türkçe / Deutsch', () {
      final l10n = lookupAppLocalizations(const Locale('de'));

      expect(l10n.languageRu, 'Русский');
      expect(l10n.languageEn, 'English');
      expect(l10n.languageTr, 'Türkçe');
      expect(l10n.languageDe, 'Deutsch');
    });
  });

  testWidgets('шторка настроек при EN показывает оба эндонима', (tester) async {
    AppSettings().write('app_locale', 'en');

    final container = ProviderContainer();
    addTearDown(container.dispose);

    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: kSupportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(child: SettingsSheet()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Русский'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
  });
}