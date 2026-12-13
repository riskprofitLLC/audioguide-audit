// Русские названия категорий POI: бейдж на странице деталей
// показывает человекочитаемое слово, а не английский id.
// Таблица категорий — единый источник для карты, легенды и
// hero-плейсхолдера (P0-8, 5-й проход).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/poi/utils/poi_category.dart';
import 'package:island_guide/l10n/app_localizations.dart';

void main() {
  test('poiCategoryLabel переводит известные категории', () {
    expect(poiCategoryLabel('bay'), 'Бухта');
    expect(poiCategoryLabel('church'), 'Церковь');
    expect(poiCategoryLabel('lighthouse'), 'Маяк');
    expect(poiCategoryLabel('anchor'), 'Якорная стоянка');
    expect(poiCategoryLabel('beach'), 'Пляж');
    expect(poiCategoryLabel('cave'), 'Пещера');
    expect(poiCategoryLabel('island'), 'Остров');
    expect(poiCategoryLabel('city'), 'Город');
    expect(poiCategoryLabel('ruins'), 'Руины');
    expect(poiCategoryLabel('cape'), 'Мыс');
    expect(poiCategoryLabel('museum'), 'Музей');
    expect(poiCategoryLabel('fort'), 'Крепость');
  });

  test('poiCategoryLabel: фолбэк для пустой и неизвестной категории', () {
    expect(poiCategoryLabel(null), 'Место');
    expect(poiCategoryLabel('unknown-category'), 'Место');
    expect(poiCategoryLabel(''), 'Место');
  });

  test('poiCategoryGlyph отдаёт зарегистрированный ассет', () {
    // Глиф всегда существующий файл из assets/map_icons_flat.
    for (final id in [
      null,
      'bay',
      'beach',
      'church',
      'fort',
      'unknown',
    ]) {
      expect(poiCategoryGlyph(id), startsWith('assets/map_icons_flat/'));
      expect(poiCategoryGlyph(id), endsWith('.png'));
    }
  });

  test('kPoiCategories: глиф каждой категории = иконка её маркера', () {
    // Глиф — плоская копия иконки МАРКЕРА той же категории:
    // hero-плейсхолдер не расходится с картой (P0-8).
    for (final entry in kPoiCategories.entries) {
      final flat = entry.value.mapIcon ?? 'map-pin.png';
      expect(entry.value.glyph, 'assets/map_icons_flat/$flat',
          reason: 'глиф «${entry.key}» должен повторять иконку маркера');
    }
  });

  test('категории с иконкой карты дают poiCategoryMapIcon', () {
    // Раньше museum/tomb/square/book/aquarium получали map-pin в
    // плейсхолдере при осмысленном маркере на карте.
    expect(poiCategoryMapIcon('museum'), 'landmark.png');
    expect(poiCategoryMapIcon('tomb'), 'archway.png');
    expect(poiCategoryMapIcon('square'), 'monument.png');
    expect(poiCategoryMapIcon('book'), 'book-open.png');
    expect(poiCategoryMapIcon('aquarium'), 'fish.png');
    expect(poiCategoryGlyph('museum'), 'assets/map_icons_flat/landmark.png');

    // Категории без иконки на карте — булавка и в плейсхолдере.
    expect(poiCategoryMapIcon('tower'), isNull);
    expect(poiCategoryMapIcon('ruins'), isNull);
    expect(poiCategoryGlyph('ruins'), 'assets/map_icons_flat/map-pin.png');

    expect(poiCategoryMapIcon(null), isNull);
    expect(poiCategoryMapIcon('unknown'), isNull);
  });

  test('poiCategoryLabelL10n: en — английские названия категорий из ARB', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(poiCategoryLabelL10n(l10n, 'city'), 'City');
    expect(poiCategoryLabelL10n(l10n, 'bay'), 'Bay');
    expect(poiCategoryLabelL10n(l10n, 'lighthouse'), 'Lighthouse');
    expect(poiCategoryLabelL10n(l10n, null), 'Place');
    expect(poiCategoryLabelL10n(l10n, 'unknown-category'), 'Place');
  });

  test('poiCategoryLabelL10n: ru — байт-в-байт как прежний poiCategoryLabel', () {
    final l10n = lookupAppLocalizations(const Locale('ru'));
    for (final id in kPoiCategories.keys) {
      expect(poiCategoryLabelL10n(l10n, id), poiCategoryLabel(id), reason: id);
    }
    expect(poiCategoryLabelL10n(l10n, null), 'Место');
  });

  test('poiCategoryLabel (чистая, без контекста) остаётся русской', () {
    // Сортировки и поиск по индексу не имеют BuildContext — ru как раньше.
    expect(poiCategoryLabel('city'), 'Город');
  });

  test('таблица покрывает все прежние названия', () {
    for (final id in [
      'anchor', 'church', 'cathedral', 'mosque', 'monastery',
      'water', 'cistern', 'lighthouse', 'viewpoint', 'tomb',
      'necropolis', 'cape', 'gallery', 'aquarium', 'university',
      'fort', 'peak', 'shrine', 'beach', 'railway', 'book',
      'museum', 'monument', 'tower', 'square', 'park', 'ski',
      'lake', 'entrance', 'street', 'village', 'valley', 'bay',
      'cave', 'island', 'city', 'ruins',
    ]) {
      expect(kPoiCategories.containsKey(id), isTrue, reason: id);
    }
  });
}
