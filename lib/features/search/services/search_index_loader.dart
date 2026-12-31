import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../content/models/region_catalog.dart';
import '../models/search_index_entry.dart';

/// Загружает поисковые индексы всех локаций (A10.2, 8-й проход).
///
/// Индексы компактные (6–26 КБ на локацию, весь каталог ~100 КБ) —
/// грузятся один раз за сессию без SQLite и без сидинга контента.
/// Битый/отсутствующий индекс локации пропускается тихо: поиск по
/// остальным работает.
///
/// Баг 11 (замечания Sonnet): записи собираются СТРОГО в порядке
/// [kLocationIds] — раньше `entries.addAll` звался из параллельных
/// задач `Future.wait`, и порядок совпадений при равном весе
/// зависел от того, какая локация прочиталась первой.
/// Путь индексного файла локации для языка контента.
///
/// Канонический `search_index.json` — ru-RU (язык бандла); для другого
/// языка индекс свой (`search_index.<locale>.json`), собранный из тех же
/// таблиц БД (`tool/build_search_index.py --lang`). Названия в индексе
/// приходят ТОЛЬКО из БД — бундлового дубля заголовков нет.
String searchIndexAssetPath(String locationId, String? contentLang) {
  final base = locationAssetBase(locationId);
  if (contentLang == null || contentLang == 'ru-RU') {
    return '$base/search_index.json';
  }
  return '$base/search_index.$contentLang.json';
}

@visibleForTesting
Future<List<SearchIndexEntry>> loadSearchIndexWith(
  Future<String> Function(String path) loadString, {
  String? contentLang,
}) async {
  // Список на локацию: Future.wait сохраняет порядок аргументов,
  // склейка идёт уже после чтения — порядок детерминирован.
  final perLocation = await Future.wait(
    kLocationIds.map((locationId) async {
      try {
        final raw = await loadString(
          searchIndexAssetPath(locationId, contentLang),
        );

        final json = jsonDecode(raw) as Map<String, dynamic>;

        final items = json['items'] as List<dynamic>;

        return [
          for (final item in items)
            SearchIndexEntry.fromJson(
              locationId,
              item as Map<String, dynamic>,
            ),
        ];
      } catch (_) {
        // Нет индекса языка у локации (например en-индекс не собран) —
        // фолбэк на канонический ru-индекс: поиск по точке хотя бы
        // работает, названия будут на языке бандла.
        if (contentLang != null && contentLang != 'ru-RU') {
          try {
            final fallback = await loadString(
              '${locationAssetBase(locationId)}/search_index.json',
            );
            final json = jsonDecode(fallback) as Map<String, dynamic>;
            return [
              for (final item in json['items'] as List<dynamic>)
                SearchIndexEntry.fromJson(
                  locationId,
                  item as Map<String, dynamic>,
                ),
            ];
          } catch (_) {
            // Индекс языка не читается — пустой результат поиска.
            return const <SearchIndexEntry>[];
          }
        }
        return const <SearchIndexEntry>[];
      }
    }),
  );

  return [
    for (final entries in perLocation) ...entries,
  ];
}

Future<List<SearchIndexEntry>> loadSearchIndex({String? contentLang}) {
  return loadSearchIndexWith(rootBundle.loadString, contentLang: contentLang);
}
