// TASK G: дублей текстов в репозитории и бандле нет.
//
// БД Frankfurt — единственный источник статей и выделений (решение
// владельца 30.11.2026): `content_meta.text` — полная статья,
// `content_meta.short` — короткое описание, `stress_places` — выделения.
// Поэтому в дереве контента не должно быть ни текстовых файлов, ни
// полей-дублей в poi.json. Тест считает count-based: любое появление
// дубля валит прогон.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Все каталоги локаций контента.
List<Directory> locationDirs() {
  final dirs = <Directory>[];

  for (final region in Directory('content').listSync()) {
    if (region is! Directory || region.path.split('/').last.startsWith('_')) {
      continue;
    }

    for (final location in region.listSync()) {
      if (location is! Directory) {
        continue;
      }

      if (File('${location.path}/poi.json').existsSync()) {
        dirs.add(location);
      }
    }
  }

  return dirs;
}

List<Map<String, dynamic>> readPois(Directory location) =>
    (jsonDecode(File('${location.path}/poi.json').readAsStringSync())
            as List<dynamic>)
        .cast<Map<String, dynamic>>();

void main() {
  final locations = locationDirs();

  test('каталог контента читается', () {
    expect(locations, isNotEmpty);
  });

  test('ни одного .md под content/**/text/**', () {
    final found = <String>[];

    for (final location in locations) {
      final textDir = Directory('${location.path}/text');

      if (!textDir.existsSync()) {
        continue;
      }

      for (final entity in textDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.md')) {
          found.add(entity.path);
        }
      }
    }

    expect(
      found,
      isEmpty,
      reason: 'статья живёт в content_meta.text БД Frankfurt; '
          'текстовые файлы удалены из репозитория и бандла',
    );
  });

  test('ни одного poi.json с полем description или highlightedWords', () {
    final problems = <String>[];
    var pois = 0;

    for (final location in locations) {
      for (final poi in readPois(location)) {
        pois++;

        for (final field in const ['description', 'highlightedWords']) {
          if (poi.containsKey(field)) {
            problems.add('${location.path}/poi.json: '
                '${poi['id']} содержит $field');
          }
        }
      }
    }

    expect(pois, greaterThan(200), reason: 'весь каталог должен быть проверен');
    expect(
      problems,
      isEmpty,
      reason: 'описание — content_meta.short, выделения — stress_places; '
          'поля-дубли в poi.json не хранятся',
    );
  });

  test('каталоги text/ не зарегистрированы в assets: pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final registered = RegExp(r'^\s*-\s*content/[^/]+/[^/]+/text/',
            multiLine: true)
        .allMatches(pubspec)
        .map((m) => m.group(0)!.trim())
        .toList();

    expect(
      registered,
      isEmpty,
      reason: 'тексты не попадают в бандл — записи text/ из assets: убраны',
    );
  });
}