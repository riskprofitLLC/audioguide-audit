// Баг 11 (замечания Sonnet): порядок записей поискового индекса
// детерминирован — строго по kLocationIds, независимо от того,
// какая локация прочиталась быстрее.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/search/models/search_index_entry.dart';
import 'package:island_guide/features/search/services/search_index_loader.dart';

// Запись точки без текстов: название и описание приходят из БД
// (TASK SEARCH-INDEX-NO-TEXTS), в индексе — только метаданные.
String _indexJson(String id) => jsonEncode({
      'items': [
        {
          'kind': 'poi',
          'id': id,
          'subtitle': '',
        },
      ],
    });

/// Локация из пути `content/<регион>/<локация>/search_index.json`.
String _locationOf(String path) => path.split('/')[2];

void main() {
  test('записи идут в порядке kLocationIds, а не завершения чтения',
      () async {
    // Задержка ОБРАТНАЯ порядку: последняя локация каталога
    // читается первой. При старой реализации (entries.addAll из
    // параллельных задач Future.wait) порядок следовал бы за
    // временем завершения, а не за списком.
    final entries = await loadSearchIndexWith((path) async {
      final locationId = _locationOf(path);

      await Future<void>.delayed(
        Duration(
          milliseconds:
              10 * (kLocationIds.length - kLocationIds.indexOf(locationId)),
        ),
      );

      return _indexJson(locationId);
    });

    expect(entries, hasLength(kLocationIds.length));

    // Порядок ровно каталожный.
    expect(
      entries.map((e) => e.locationId).toList(),
      kLocationIds,
    );

    for (var i = 0; i < kLocationIds.length; i++) {
      expect(entries[i].id, kLocationIds[i]);
    }
  });

  test('запись точки грузится без названия и описания', () async {
    // Тексты точек в индексе нет: читатель берёт их из БД, поэтому
    // загрузчик обязан отдавать запись с null в title/desc, а не падать.
    final entries = await loadSearchIndexWith(
      (_) async => _indexJson('poi-01'),
    );

    final entry = entries.first;

    expect(entry.kind, SearchEntryKind.poi);
    expect(entry.id, 'poi-01');
    expect(entry.title, isNull);
    expect(entry.desc, isNull);
  });

  test('имя каталога у локации и маршрута читается как раньше', () async {
    final entries = await loadSearchIndexWith(
      (_) async => jsonEncode({
        'items': [
          {'kind': 'location', 'id': 'gemiler', 'title': 'Гемилер'},
          {'kind': 'trail', 'id': 'trail-01', 'title': 'Маршрут по острову'},
        ],
      }),
    );

    // Локаций в каталоге много — у каждой индекс свой, но содержимое
    // стаба одинаковое; проверяем первую пару записей.
    expect(entries.first.title, 'Гемилер');
    expect(entries[1].title, 'Маршрут по острову');
  });

  test('язык контента: читается search_index.<lang>.json', () async {
    // Названия в индексе приходят из БД того же языка: для en читается
    // свой файл, канонический ru-индекс не трогается.
    final paths = <String>[];

    final entries = await loadSearchIndexWith((path) async {
      paths.add(path);
      return _indexJson(_locationOf(path));
    }, contentLang: 'en-US');

    expect(entries, hasLength(kLocationIds.length));
    expect(
      paths,
      kLocationIds
          .map((id) => '${locationAssetBase(id)}/search_index.en-US.json')
          .toList(),
    );
  });

  test('нет индекса языка — фолбэк на канонический ru', () async {
    final entries = await loadSearchIndexWith((path) async {
      if (path.endsWith('search_index.en-US.json')) {
        throw Exception('нет файла');
      }
      return _indexJson(_locationOf(path));
    }, contentLang: 'en-US');

    expect(entries, hasLength(kLocationIds.length));
  });

  test('битый индекс локации пропускается, порядок остальных сохранён',
      () async {
    final entries = await loadSearchIndexWith((path) async {
      final locationId = _locationOf(path);

      if (locationId == kLocationIds.first) {
        throw const FormatException('битый json');
      }

      return _indexJson(locationId);
    });

    expect(
      entries.map((e) => e.locationId).toList(),
      kLocationIds.skip(1).toList(),
    );
  });
}
