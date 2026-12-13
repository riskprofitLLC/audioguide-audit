// ADD-TURKISH: турецкая локаль интерфейса — третья в проекте.
// Стеллажи: kSupportedLocales резолвит tr, пак контента маппится в tr-TR,
// карточка настроек показывает пункт «Türkçe» на своём языке.
// ADD-GERMAN: немецкая локаль — четвёртая; см. de_ui_locale_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/settings/presentation/settings_sheet.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';
import 'package:island_guide/l10n/app_localizations.dart';

void main() {
  test('kSupportedLocales — четыре локали: ru, en, tr, de', () {
    expect(kSupportedLocales.map((l) => l.languageCode).toList(),
        ['ru', 'en', 'tr', 'de']);
    expect(kDefaultLocale.languageCode, 'ru');
  });

  test('localeFromCode знает tr и de и не знает мусор', () {
    expect(localeFromCode('tr'), const Locale('tr'));
    expect(localeFromCode('de'), const Locale('de'));
    expect(localeFromCode('fr'), isNull);
    expect(localeFromCode(''), isNull);
    expect(localeFromCode(null), isNull);
  });

  test('packLocaleForUiLocale: ru→ru-RU, en→en-US, tr→tr-TR, de→de-DE', () {
    expect(packLocaleForUiLocale(const Locale('ru')), 'ru-RU');
    expect(packLocaleForUiLocale(const Locale('en')), 'en-US');
    expect(packLocaleForUiLocale(const Locale('tr')), 'tr-TR');
    expect(packLocaleForUiLocale(const Locale('de')), 'de-DE');
  });

  testWidgets('карточка настроек показывает три языка, турецкий — Türkçe',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('ru'),
          supportedLocales: kSupportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(child: SettingsSheet()),
          ),
        ),
      ),
    );

    expect(find.text('Язык'), findsOneWidget);
    expect(find.text('Русский'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    // Название языка — на своём языке (решение владельца).
    expect(find.text('Türkçe'), findsOneWidget);
    expect(find.text('Deutsch'), findsOneWidget);
  });
}