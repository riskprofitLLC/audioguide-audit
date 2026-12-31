/// Чистая логика страницы карты: сортировка категорий POI
/// по локализованному названию.
///
/// Вынесено из `map_page.dart`: функции не зависят от виджета,
/// поэтому тестируются напрямую.
library;

import '../../../l10n/app_localizations.dart';
import '../../poi/models/poi.dart';
import '../../poi/utils/poi_category.dart';

/// Категории POI локации, отсортированные по локализованному
/// названию (N6: в en — английский алфавит, в ru — как раньше).
List<String> sortedCategories(List<Poi> pois, AppLocalizations l10n) {
  final categories = <String>{};

  for (final poi in pois) {
    final category = poi.category;

    if (category != null && category.isNotEmpty) {
      categories.add(category);
    }
  }

  final sorted = categories.toList()
    ..sort((a, b) => poiCategoryLabelL10n(l10n, a)
        .compareTo(poiCategoryLabelL10n(l10n, b)));

  return sorted;
}

/// Все известные категории, отсортированные по локализованному
/// названию (чипы легенды карты).
List<String> sortedCategoryIds(AppLocalizations l10n) {
  final ids = kPoiCategories.keys.toList()
    ..sort((a, b) => poiCategoryLabelL10n(l10n, a)
        .compareTo(poiCategoryLabelL10n(l10n, b)));

  return ids;
}
