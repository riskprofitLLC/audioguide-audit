// Регрессия стража no_hardcoded_russian_test (N-guard аудита #3):
// сканер обязан находить кириллицу внутри интерполяций с вложенными
// кавычками — прежний regex по кавычкам такой литерал терял.

import 'package:flutter_test/flutter_test.dart';

import 'support/russian_literal_scanner.dart';

void main() {
  final cyrillic = RegExp(r'[А-Яа-яЁё]');

  test(r'вложенный литерал с кириллицей внутри ${...} с одинарными кавычками',
      () {
    const code =
        r"value: '${weather.windSpeed.round()}' '${narrow ? '' : ' м/с'}',";
    final literals = extractStringLiterals(code);
    expect(
      literals.any((l) => cyrillic.hasMatch(l)),
      isTrue,
      reason:
          'литерал « м/с» внутри вложенной кавычки должен быть найден: $literals',
    );
  });

  test(r'вложенный литерал с кириллицей внутри ${...} с двойными кавычками',
      () {
    const code = r'value: "${narrow ? "" : " м"}";';
    final literals = extractStringLiterals(code);
    expect(literals.any((l) => cyrillic.hasMatch(l)), isTrue,
        reason: 'литерал « м» должен быть найден: $literals');
  });

  test(r'обычный литерал, экранированная кавычка и ${} без вложенных строк',
      () {
    const code = r"final s = 'привет \'мир\'' + '${a + b}';";
    final literals = extractStringLiterals(code);
    expect(literals, contains(r"привет \'мир\'"));
    // содержимое интерполяции — код, а не литерал: не должно попадать
    expect(literals, isNot(contains('a + b')));
  });

  test('без кириллицы — ложного срабатывания нет', () {
    const code = r"value: '${n.round()}' '${narrow ? '' : ' m/s'}',";
    final literals = extractStringLiterals(code);
    expect(literals.any((l) => cyrillic.hasMatch(l)), isFalse,
        reason:
            'английские единицы не должны давать ложного срабатывания: $literals');
  });

  // Слепое пятно аудита UI #1: прежний страж резал строку по первому `//`,
  // поэтому кириллица после `//` ВНУТРИ строки была невидима.
  test(r"'//' внутри строки — не комментарий, литерал находится", () {
    const code =
        r"label: Text('Сайт https://example.ru — откройте в браузере'), // настоящий комментарий";
    final literals = extractStringLiterals(code);
    expect(
      literals.any((l) => l.contains('https://example.ru')),
      isTrue,
      reason: 'литерал с URL должен быть найден целиком: $literals',
    );
    expect(
      literals.any((l) => l.contains('настоящий комментарий')),
      isFalse,
      reason: 'содержимое комментария — не литерал: $literals',
    );
  });

  test('кавычка внутри комментария не открывает строку', () {
    const code = "// 'это не литерал'\nfinal x = 'да';";
    final literals = extractStringLiterals(code);
    expect(literals, contains('да'));
    expect(literals.any((l) => l.contains('не литерал')), isFalse,
        reason: 'lit: $literals');
  });

  test('кавычка внутри блочного комментария не открывает строку', () {
    const code = "/* 'нет' */ var s = 'есть';";
    final literals = extractStringLiterals(code);
    expect(literals, contains('есть'));
    expect(literals.any((l) => l.contains('нет')), isFalse,
        reason: 'lit: $literals');
  });

  // Слепое пятно аудита UI #2: многострочные литералы '''…'''.
  test('многострочный литерал: кириллица на отдельной строке видна, '
      'номер строки — начало литерала', () {
    const code = "var sql = '''\nSELECT * FROM t\nWHERE name = 'КилLikes'\n''';";
    final withLines = extractStringLiteralsWithLines(code);
    final hit = withLines.where((l) => cyrillic.hasMatch(l.text)).toList();
    expect(hit, hasLength(1));
    expect(hit.single.text, contains('КилLikes'));
    expect(hit.single.line, 1, reason: 'литерал начинается на строке 1');
  });

  test('raw-строка: обратный слеш не экранирует кавычку', () {
    const code = r"var p = r'C:\new\путь\';";
    final literals = extractStringLiterals(code);
    expect(literals.any((l) => l.contains(r'C:\new\путь\')), isTrue,
        reason: 'lit: $literals');
  });

  test('stripComments: комментарии забелены, литералы и переводы строк '
      'на месте', () {
    const code = "var s = 'https://x'; // комм\n/* блочный 'кавычка' */ var t = 1;";
    final stripped = stripComments(code);
    expect(stripped, contains("'https://x'"));
    expect(stripped.contains('комм'), isFalse);
    expect(stripped.contains('блочный'), isFalse);
    expect(stripped.contains('кавычка'), isFalse);
    expect(stripped.split('\n'), hasLength(2), reason: 'номера строк не плывут');
    expect(stripped, contains('var t = 1;'));
  });
}
