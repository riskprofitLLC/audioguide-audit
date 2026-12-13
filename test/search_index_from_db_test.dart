// TASK SEARCH-INDEX-NO-TEXTS: поисковый индекс не несёт текстов точек.
//
// Название точки (`content_meta.title`) и фрагмент описания живут только в
// БД: читатель берёт их из ответа `/content/location/<island>` с кешем
// устройства (applyDbTextsToSearchEntries). В индексе остаются метаданные
// для матчинга без текста статьи — kind/id/number/category/lat/lng — и
// имена каталога (локации/маршруты) из `content_meta.name`.
//
// Тест считает count-based по всем локациям и обоим языкам.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Индексы поиска локации: канонический + по языкам контента.
List<File> indexFiles(Directory location) =>
    location
        .listSync()
        .whereType<File>()
        .where((f) =>
            RegExp(r'^search_index(\.[A-Za-z-]+)?\.json$')
                .hasMatch(f.uri.pathSegments.last))
        .toList();

void main() {
  final locations = Directory('content')
      .listSync()
      .whereType<Directory>()
      .where((r) => !r.uri.pathSegments.last.startsWith('_'))
      .expand((r) => r.listSync().whereType<Directory>())
      .where((l) => File('${l.path}/poi.json').existsSync())
      .toList();

  test('каталог контента читается', () {
    expect(locations, isNotEmpty);
  });

  test('у каждой локации есть индекс поиска', () {
    final missing = locations
        .where((l) => indexFiles(l).isEmpty)
        .map((l) => l.path)
        .toList();

    expect(missing, isEmpty,
        reason: 'индекс строится командой build_search_index.py');
  });

  test('страж: у poi-записей индекса нет полей title и desc', () {
    // Единственный источник текстов точек — БД. Поле в индексе = дубль
    // текста вне БД, гейт check_assets.py его не пропускает.
    final withTexts = <String>[];
    var checked = 0;

    for (final location in locations) {
      for (final index in indexFiles(location)) {
        final data =
            jsonDecode(index.readAsStringSync()) as Map<String, dynamic>;
        final items = (data['items'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .where((i) => i['kind'] == 'poi');

        for (final item in items) {
          checked++;
          for (final field in const ['title', 'desc']) {
            if (item.containsKey(field)) {
              withTexts.add('${index.path}: ${item['id']} → $field');
            }
          }
        }
      }
    }

    expect(checked, greaterThan(200),
        reason: 'индексы обоих языков должны быть проверены');
    expect(withTexts, isEmpty,
        reason: 'название и описание точки читатель берёт из БД');
  });

  test('у poi-записей остались метаданные для матчинга без текста', () {
    // Без них поиск не смог бы ни отфильтровать по категории, ни
    // показать дистанцию, ни открыть точку.
    final broken = <String>[];

    for (final location in locations) {
      for (final index in indexFiles(location)) {
        final data =
            jsonDecode(index.readAsStringSync()) as Map<String, dynamic>;
        final items = (data['items'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .where((i) => i['kind'] == 'poi');

        for (final item in items) {
          final id = item['id'] as String?;
          if (id == null || id.isEmpty) {
            broken.add('${index.path}: запись без id');
            continue;
          }
          if (item['category'] == null ||
              item['lat'] == null ||
              item['lng'] == null ||
              item['subtitle'] == null) {
            broken.add('${index.path}: $id без category/lat/lng/subtitle');
          }
        }
      }
    }

    expect(broken, isEmpty);
  });

  test('имена каталога в индексе есть — они из content_meta.name', () {
    // Локации и маршруты по-прежнему получают название из индекса языка:
    // отдельного дубля имён вне БД у них нет.
    final untitled = <String>[];

    for (final location in locations) {
      for (final index in indexFiles(location)) {
        final data =
            jsonDecode(index.readAsStringSync()) as Map<String, dynamic>;
        final items = (data['items'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .where((i) => i['kind'] != 'poi');

        for (final item in items) {
          if (((item['title'] as String?) ?? '').trim().isEmpty) {
            untitled.add('${index.path}: ${item['kind']}/${item['id']}');
          }
        }
      }
    }

    expect(untitled, isEmpty);
  });
}