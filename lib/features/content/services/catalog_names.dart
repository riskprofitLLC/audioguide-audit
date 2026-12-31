/// Имена каталога (регионы / локации / маршруты) языка контента.
///
/// Единственный источник имён — БД (`content_meta`, field=`name`): в бандле
/// их нет вовсе (поля `name` убраны из манифестов локаций и регионов и из
/// свойств `trails.geojson`, захардкоженные имена убраны из каталога).
/// Устройство получает их готовыми на язык контента из поисковых индексов,
/// которые собирает из БД `tool/build_search_index.py --lang`
/// (`search_index.<locale>.json`) — как и описания точек для поиска.
///
/// Почему индекс поиска, а не отдельный сущность-запрос к БД:
///   офлайн-first не ломается — имена лежат в бандле на оба языка и не
///   требуют сети на первом кадре;
///   сверху накладывается живой ответ БД там, где он уже загружен.
///
/// Фолбэка на русский индекс НЕТ намеренно: для языка без индекса имён нет,
/// и UI показывает «название недоступно», а не русский дубль.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/logger.dart';
import '../../settings/providers/locale_provider.dart';
import '../models/manifest.dart';
import '../models/region_catalog.dart';
import '../../trails/models/trail.dart';
import '../services/lang_pack_service.dart' show packLocaleForUiLocale;
import '../../search/services/search_index_loader.dart' show searchIndexAssetPath;

/// Имена каталога одного языка контента.
class CatalogNames {
  const CatalogNames({
    this.regions = const {},
    this.locations = const {},
    this.trails = const {},
  });

  const CatalogNames.empty()
      : regions = const {},
        locations = const {},
        trails = const {};

  /// id региона -> название.
  final Map<String, String> regions;

  /// id локации -> название.
  final Map<String, String> locations;

  /// `<локация>/<маршрут>` -> название.
  final Map<String, String> trails;

  String? regionName(String regionId) => regions[regionId];

  String? locationName(String locationId) => locations[locationId];

  String? trailName(String locationId, String trailId) =>
      trails['$locationId/$trailId'];

  bool get isEmpty =>
      regions.isEmpty && locations.isEmpty && trails.isEmpty;
}

/// Имена каталога из записей поискового индекса одной локации.
///
/// Запись локации несёт название локации в `title`, а название её региона —
/// в `subtitle` (так собирает индекс генератор); запись маршрута — название
/// маршрута в `title`. Остальные записи индекса имён каталога не дают.
CatalogNames parseCatalogNamesJson(
  String raw, {
  required String locationId,
}) {
  try {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final items = json['items'] as List<dynamic>;
    return _fromItems(items.cast<Map<String, dynamic>>(), locationId);
  } catch (error) {
    AppLogger.warning('[CatalogNames] $locationId не разобран: $error');
    return const CatalogNames.empty();
  }
}

CatalogNames _fromItems(List<Map<String, dynamic>> items, String locationId) {
  final regions = <String, String>{};
  final locations = <String, String>{};
  final trails = <String, String>{};
  for (final item in items) {
    switch (item['kind']) {
      case 'location':
        final title = item['title'] as String?;
        if (title == null || title.isEmpty) continue;
        locations[item['id'] as String? ?? locationId] = title;
        // Название региона живёт в подзаголовке записи локации; ключ региона
        // берём из поля `region`, а не разбором строки «регион · локация».
        // Локация вне каталога имён не даёт: regionOfLocation бросает
        // StateError('Bad state: No element') — AU-X5.
        final catalogRegion = regionOfLocationOrNull(locationId);
        if (catalogRegion == null) continue;
        final region = item['region'] as String? ?? catalogRegion.id;
        regions[region] ??= item['subtitle'] as String? ?? '';
      case 'trail':
        final title = item['title'] as String?;
        if (title == null || title.isEmpty) continue;
        trails['$locationId/${item['id']}'] ??= title;
    }
  }
  return CatalogNames(
    regions: regions,
    locations: locations,
    trails: trails,
  );
}

/// Имена каталога всех локаций для языка контента.
///
/// Язык без индекса у локации не откатывается на русский индекс: имя тогда
/// просто отсутствует.
Future<CatalogNames> loadCatalogNames({String? contentLang}) async {
  final perLocation = await Future.wait(
    kLocationIds.map((locationId) async {
      try {
        final raw =
            await rootBundle.loadString(searchIndexAssetPath(
          locationId,
          contentLang,
        ));
        return parseCatalogNamesJson(raw, locationId: locationId);
      } catch (_) {
        // Нет индекса языка у локации — имён этой локации нет.
        return const CatalogNames.empty();
      }
    }),
  );

  return mergeCatalogNames(perLocation);
}

/// Склейка имён нескольких локаций в один каталог.
CatalogNames mergeCatalogNames(List<CatalogNames> parts) {
  if (parts.every((p) => p.isEmpty)) return const CatalogNames.empty();
  final regions = <String, String>{};
  final locations = <String, String>{};
  final trails = <String, String>{};
  for (final part in parts) {
    regions.addAll(part.regions);
    locations.addAll(part.locations);
    trails.addAll(part.trails);
  }
  return CatalogNames(
    regions: regions,
    locations: locations,
    trails: trails,
  );
}

/// Имена каталога для текущего языка интерфейса (`null` локаль — язык
/// бандла). Меняется вместе с локалью без перезагрузки страницы.
final catalogNamesProvider =
    FutureProvider<CatalogNames>((ref) async {
  final lang = packLocaleForUiLocale(ref.watch(localeProvider));
  return loadCatalogNames(contentLang: lang);
});

/// Манифест региона с названием из каталога языка контента.
///
/// Имени в каталоге нет (локация без индекса этого языка) — манифест
/// остаётся как есть: в бандле русского дубля названия нет.
Manifest withCatalogRegionName(
  Manifest manifest,
  CatalogNames? names,
) {
  final name = names?.regionName(manifest.id);
  return name == null || name.isEmpty ? manifest : manifest.withName(name);
}

/// Манифест локации с названием из каталога языка контента.
Manifest withCatalogLocationName(
  Manifest manifest,
  CatalogNames? names,
) {
  final name = names?.locationName(manifest.id);
  return name == null || name.isEmpty ? manifest : manifest.withName(name);
}

/// Маршруты локации с названиями из каталога языка контента.
List<Trail> applyCatalogTrailNames(
  List<Trail> trails,
  CatalogNames? names,
  String islandId,
) {
  if (names == null || names.trails.isEmpty) return trails;
  return [
    for (final trail in trails)
      if (names.trailName(islandId, trail.id) case final name?
          when name.isNotEmpty)
        trail.withName(name)
      else
        trail,
  ];
}