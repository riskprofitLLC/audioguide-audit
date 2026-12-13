// N19 аудита #3: единицы в чипе погоды на карте («м/с», «м») идут из ARB,
// в EN-режиме чип показывает «m/s»/«m», кириллицы нет.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/presentation/widgets/weather_chip.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';
import 'package:island_guide/features/weather/models/weather.dart';
import 'package:island_guide/l10n/app_localizations.dart';

const _weather = LocationWeather(
  temperature: 24,
  windSpeed: 7,
  windDirection: 275,
  weatherCode: 0,
  waveHeight: 0.4,
  daily: [],
);

Future<void> pumpChip(WidgetTester tester, Locale locale, {bool narrow = false}) {
  return tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: kSupportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Center(
          child: WeatherChip(weather: _weather, onTap: () {}, narrow: narrow),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('ru: чип погоды — «7 м/с» и «0.4 м»', (tester) async {
    await pumpChip(tester, const Locale('ru'));
    expect(find.text('7 м/с'), findsOneWidget);
    expect(find.text('0.4 м'), findsOneWidget);
  });

  testWidgets('en: чип погоды — «7 m/s» и «0.4 m», кириллицы нет',
      (tester) async {
    await pumpChip(tester, const Locale('en'));
    expect(find.text('7 m/s'), findsOneWidget);
    expect(find.text('0.4 m'), findsOneWidget);
    final cyr = RegExp(r'[А-Яа-яЁё]');
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .toList();
    expect(texts.where((t) => cyr.hasMatch(t)), isEmpty,
        reason: 'видимые строки чипа: $texts');
  });

  testWidgets('en narrow: только числа, без единиц и кириллицы', (tester) async {
    await pumpChip(tester, const Locale('en'), narrow: true);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('0.4'), findsOneWidget);
    expect(find.textContaining('m/s'), findsNothing);
  });
}
