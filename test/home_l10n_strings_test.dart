// Регрессия l10n главной: видимые строки домашних виджетов идут из ARB,
// а не хардкодом по-русски («Продолжить», «Развернуть», «аудио …» и т.п.).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/features/poi/presentation/widgets/poi_list_tile.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';
import 'package:island_guide/l10n/app_localizations.dart';

void main() {
  Future<void> pumpLocalized(
    WidgetTester tester,
    Locale locale,
    Widget child,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: kSupportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Center(child: child)),
      ),
    );
  }

  const poi = Poi(
    id: 'poi-01',
    title: 'Точка',
    latitude: 36.6,
    longitude: 29.1,
    category: 'bay',
    audioMs: 317000,
  );

  Widget tile() => PoiListTile(
        poi: poi,
        islandId: 'bay',
        isFavorite: false,
        onFavoriteToggle: () {},
      );

  testWidgets('en: подзаголовок плитки — «audio 05:17»', (tester) async {
    await pumpLocalized(tester, const Locale('en'), tile());
    expect(find.textContaining('audio 05:17'), findsOneWidget);
  });

  testWidgets('ru: подзаголовок плитки — «аудио 05:17» (байт-в-байт как раньше)',
      (tester) async {
    await pumpLocalized(tester, const Locale('ru'), tile());
    expect(find.textContaining('аудио 05:17'), findsOneWidget);
  });

  testWidgets('en: категория в подзаголовке плитки — «Bay», не «Бухта»',
      (tester) async {
    await pumpLocalized(tester, const Locale('en'), tile());
    expect(find.textContaining('Bay · audio 05:17'), findsOneWidget);
    expect(find.textContaining('Бухта'), findsNothing);
  });

  testWidgets('ru: категория в подзаголовке — «Бухта» (байт-в-байт)', (tester) async {
    await pumpLocalized(tester, const Locale('ru'), tile());
    expect(find.textContaining('Бухта · аудио 05:17'), findsOneWidget);
  });

  test('ARB: новые ключи мета-строки точки в en/ru', () {
    final en = AppLocalizations.localizationsDelegates; // делегаты подключены в app.dart
    expect(en, isNotEmpty);
    final lEn = lookupAppLocalizations(const Locale('en'));
    final lRu = lookupAppLocalizations(const Locale('ru'));
    expect(lEn.readingMinutes(3), 'reading ~3 min');
    expect(lRu.readingMinutes(3), 'чтение ~3 мин');
    expect(lEn.poiNoAudio, 'No audio for this place yet');
    expect(lRu.poiNoAudio, 'Для этого места нет аудио');
    expect(lEn.poiFallbackTitle, 'Point of interest');
    expect(lRu.poiFallbackTitle, 'Достопримечательность');
    expect(lEn.trailFallbackTitle, 'Route');
    expect(lRu.trailFallbackTitle, 'Маршрут');
    expect(lEn.trailPointsSection, 'Route points');
    expect(lRu.trailPointsSection, 'Точки маршрута');
    expect(lEn.allCategories, 'All');
    expect(lRu.allCategories, 'Все');
  });
}
