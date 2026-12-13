// Страж TASK TEXTS-DRAFTS: под content/ нет сводок-черновиков текстов.
//
// Правило владельца (02.12.2026): «в проекте не должно быть текстов вне
// БД». Сводки `<локация>_texts.md` собирает tool/build_texts_doc.py из
// БД Frankfurt для вычитки — это черновик, место ему вне git (`tmp/`).
// В content/ семь таких файлов (746 КБ) были мёртвым дублем статей:
// приложение их не читает, источник — content_meta.text БД.
//
// Тест считает count-based и повторяет маску гейта
// tool/check_assets.py (`validate_no_texts_drafts`, TEXTS_DRAFT_MASK):
// появление файла валит и прогон тестов, и сборку.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Маска черновика: `<что угодно>_texts<что угодно>.md`. Повторяет
// TEXTS_DRAFT_MASK в tool/check_assets.py — менять только вместе.
bool isTextsDraft(String name) => name.contains('_texts') && name.endsWith('.md');

// Пороги покрытия: ниже — страж ослеп и «проверяет» пустое дерево.
const minLocations = 12;

List<Directory> locationDirs() {
  final dirs = <Directory>[];

  for (final region in Directory('content').listSync()) {
    if (region is! Directory) continue;
    if (region.path.split('/').last.startsWith('_')) continue;

    for (final location in region.listSync()) {
      if (location is! Directory) continue;
      if (File('${location.path}/poi.json').existsSync()) {
        dirs.add(location);
      }
    }
  }

  return dirs;
}

void main() {
  test('каталог контента просканирован', () {
    expect(
      locationDirs().length,
      greaterThanOrEqualTo(minLocations),
      reason: 'страж должен проверять весь каталог, а не пустое дерево',
    );
  });

  test('ни одного файла *_texts*.md под content/', () {
    final found = <String>[];

    for (final entity in Directory('content').listSync(recursive: true)) {
      if (entity is! File) continue;
      if (isTextsDraft(entity.path.split('/').last)) {
        found.add(entity.path);
      }
    }

    expect(
      found,
      isEmpty,
      reason: 'сводка-черновик текстов живёт вне git (tmp/), статьи — в '
          'content_meta.text БД Frankfurt; удали файл',
    );
  });

  test('pubspec.yaml не регистрирует сводки в assets:', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final registered = RegExp(r'^\s*-\s*\S*_texts\S*\.md\b', multiLine: true)
        .allMatches(pubspec)
        .map((m) => m.group(0)!.trim())
        .toList();

    expect(
      registered,
      isEmpty,
      reason: 'сводки не попадают в бандл — записей _texts в assets: нет',
    );
  });

  test('.gitignore не прячет сводки от git', () {
    // Правило игнора для такой маски снято намеренно: иначе git молча
    // проглотил бы новый черновик и гейт check_assets.py его не увидел.
    final ignore = File('../../.gitignore').readAsStringSync();
    final hiding = RegExp(r'^\s*/?\S*_texts\S*\.md\S*\s*$', multiLine: true)
        .allMatches(ignore)
        .map((m) => m.group(0)!.trim())
        .toList();

    expect(
      hiding,
      isEmpty,
      reason: 'файл *_texts*.md обязан быть виден git, а не игнорироваться',
    );
  });
}