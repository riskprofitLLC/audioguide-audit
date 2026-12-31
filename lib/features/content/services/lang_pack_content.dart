import '../../poi/models/poi.dart';
import '../../search/models/search_index_entry.dart';
import '../../trails/models/trail.dart';
import '../models/lang_pack.dart';
import '../models/region_catalog.dart';


/// Накладывает записи языкового пакета на точки из бандла:
/// title/description/аудио берутся из пака, координаты/фото/категории/
/// маршруты остаются из bundled poi.json. Точки без записи в паке — как есть.
List<Poi> applyPackToPois(List<Poi> pois, Map<String, PackPoiEntry>? pack) {
  if (pack == null || pack.isEmpty) return pois;
  return [
    for (final poi in pois)
      pack[poi.id] != null ? poi.withPackEntry(pack[poi.id]!) : poi,
  ];
}


/// Накладывает переведённые названия маршрутов из манифеста пакета
/// (ключи `<islandId>/<trailId>`). Без пака — список как есть.
List<Trail> applyPackToTrails(
  List<Trail> trails,
  LangPackManifest? manifest,
  String islandId,
) {
  if (manifest == null) return trails;
  return [
    for (final trail in trails)
      manifest.meta.trails['$islandId/${trail.id}'] != null
          ? trail.withName(manifest.meta.trails['$islandId/${trail.id}']!)
          : trail,
  ];
}


/// Переведённое название региона из пакета или null.
String? packRegionName(LangPackManifest? manifest, String regionId) {
  return manifest?.meta.regions[regionId];
}


/// Переведённое название локации из пакета или null.
String? packLocationName(LangPackManifest? manifest, String locationId) {
  return manifest?.meta.locations[locationId];
}


/// Накладывает имена каталога из манифеста языкового пака на записи
/// поискового индекса (бандловый индекс — всегда ru): названия
/// маршрутов/локаций и подзаголовок «регион · локация».
///
/// Названия и описания ТОЧЕК пак не несёт вовсе (TASK SEARCH-INDEX-NO-TEXTS:
/// тексты точек живут только в БД), поэтому у poi-записей меняется лишь
/// подзаголовок. Без пака список возвращается как есть.
List<SearchIndexEntry> applyPackToSearchEntries(
  List<SearchIndexEntry> entries,
  LangPackManifest? manifest,
  Map<String, Map<String, PackPoiEntry>?> packByIsland,
) {
  if (manifest == null) return entries;
  return [
    for (final e in entries)
      switch (e.kind) {
        SearchEntryKind.poi => () {
            final subtitle = _packSubtitle(manifest, e.locationId);
            return subtitle == null ? e : e.copyWith(subtitle: subtitle);
          }(),
        SearchEntryKind.trail => () {
            final name = manifest.meta.trails['${e.locationId}/${e.id}'];
            final subtitle = _packSubtitle(manifest, e.locationId);
            if (name == null && subtitle == null) return e;
            return e.copyWith(
              title: name ?? e.title,
              subtitle: subtitle ?? e.subtitle,
            );
          }(),
        SearchEntryKind.location => () {
            final name = manifest.meta.locations[e.id];
            // Локация вне каталога не даёт региона: regionOfLocation
            // бросает StateError('Bad state: No element') — AU-X5.
            final catalogRegion = regionOfLocationOrNull(e.id);
            if (catalogRegion == null) return e;
            final region = packRegionName(manifest, catalogRegion.id);
            if (name == null && region == null) return e;
            return e.copyWith(
              title: name ?? e.title,
              subtitle: region ?? e.subtitle,
            );
          }(),
      },
  ];
}


/// Подзаголовок «регион · локация» из пака (оба названия есть) или null.
String? _packSubtitle(LangPackManifest manifest, String locationId) {
  // Локация вне каталога подзаголовка не даёт (AU-X5): без региона
  // строка «регион · локация» была бы выдуманной.
  final catalogRegion = regionOfLocationOrNull(locationId);
  if (catalogRegion == null) return null;
  final region = packRegionName(manifest, catalogRegion.id);
  final location = packLocationName(manifest, locationId);
  if (region == null || location == null) return null;
  return '$region · $location';
}
