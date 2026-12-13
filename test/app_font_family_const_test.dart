// TASK FONT-FAMILY-CONST: семейство шрифта приложения живёт РОВНО в
// одной константе kAppFontFamily (lib/app/design_tokens.dart).
//
// Страж запрещает любой строковый литерал в роли fontFamily по всему
// lib/ — и прежний 'Caveat', и любое будущее семейство: смена шрифта
// это правка ОДНОЙ строки константы (+ файл ассета в pubspec.yaml),
// а не охота по 28 местам.
//
// Второй тест связывает константу с pubspec.yaml: правка константы без
// правки регистрации семейства молча ломает шрифт при сборке — гейт
// ловит расхождение ДО сборки.


import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';

import 'support/repo_file.dart';

/// Литерал семейства в роли значения fontFamily (любая кавычка).
final RegExp _familyLiteral =
    RegExp(r'''fontFamily\s*:\s*(['"])([^'"]*)\1''');

void main() {
  test('страж: в lib/ нет литерала семейства шрифта вне константы', () {
    final offenders = <String>[];

    for (final file in repoDir('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.replaceAll(r'\', '/').endsWith('.dart'))) {
      final path = file.path.replaceAll(r'\', '/');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        // Строки-комментарии правило не нарушают.
        final trimmed = line.trim();
        if (trimmed.startsWith('//') || trimmed.startsWith('*')) continue;
        if (_familyLiteral.hasMatch(line)) {
          offenders.add('$path:${i + 1}');
          offenders.add('    $trimmed');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'семейство шрифта захардкожено вне kAppFontFamily — '
          'верните константу из design_tokens.dart:\n'
          '${offenders.join('\n')}',
    );
  });

  test('kAppFontFamily согласована с регистрацией семейства в pubspec', () {
    final pubspec = readRepoFile('pubspec.yaml');
    final fontsBlock = pubspec.substring(pubspec.indexOf('fonts:'));
    final match = RegExp(r'-\s*family:\s*([^\s]+)').firstMatch(fontsBlock);

    expect(
      match,
      isNotNull,
      reason: 'в pubspec.yaml не найдена регистрация fonts/family',
    );

    expect(
      match!.group(1),
      kAppFontFamily,
      reason:
          'kAppFontFamily ($kAppFontFamily) не совпадает с семейством '
          'pubspec.yaml (${match.group(1)}) — шрифт не применится',
    );
  });
}