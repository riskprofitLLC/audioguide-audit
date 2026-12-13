// AUDIT4-VERIFY (audit3-code #13): парсер «Экскурсии по Анталье» не пишет файлы.
//
// TASK G удалил каталог content/*/*/text/, TASK F1b — поле description в
// poi.json, но разовый мигратор умел создавать оба артефакта. Гейт держит
// контракт на уровне исходника: отказ вместо записи, страж против возврата
// записи и подключение сельфтеста в verify.sh.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Маркеры записи файлов: их появление в коде означает возврат удалённых
/// артефактов (каталог text/ и поле description в poi.json).
const kWriteMarkers = <String>[
  'write_text',
  'mkdir',
  'unlink',
  '.glob(',
  '.md',
  '/text/',
  // им сериализовали poi.json с удалённым полем description
  'json.dumps',
];

/// Тело функции от её `def` до следующего `def` или конца файла.
String _functionBody(String source, String name) {
  final start = source.indexOf('def $name(');
  expect(start, greaterThan(-1), reason: 'функция $name не найдена');
  final rest = source.substring(start);
  final next = rest.indexOf('\ndef ', 4);
  return next == -1 ? rest : rest.substring(0, next);
}

/// Строки КОДА модуля: без докстрингов, комментариев и самого стража.
///
/// Повторяет логику `_code_text()` питоновского сельфтеста: маркер записи
/// мог бы лечь в докстринг с историей («раньше писали text/way/*.md») или в
/// список запрещённых строк самого стража — оба места не являются кодом.
String _codeOnly(String source) {
  var code = source.replaceAll(RegExp(r'""".*?"""', dotAll: true), '');
  code = code
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('#'))
      .join('\n');
  for (final guard in ['_selftest', '_code_text']) {
    final start = code.indexOf('def $guard(');
    if (start == -1) continue;
    final rest = code.substring(start);
    final next = rest.indexOf('\ndef ', 4);
    code = code.substring(0, start) + (next == -1 ? '' : rest.substring(next));
  }
  return code;
}

void main() {
  final script = File('tool/parse_ekskursiya.py').readAsStringSync();
  final verify = File('tool/verify.sh').readAsStringSync();

  test('докстринг описывает отказ, а не актуальное поведение', () {
    expect(script.trimLeft(), startsWith('#!/usr/bin/env python3'));
    expect(script, contains('Отказ:'));
    // актуальное поведение названо удалённым, а не действующим
    expect(script, contains('больше не пишет файлы'));
    expect(script, contains('TASK G / F1b'));
    // актуальные инструменты текста названы
    expect(script, contains('db_load_texts.py'));
    expect(script, contains('build_search_index.py'));
  });

  test('запуск даёт явный отказ с кодом 2', () {
    final body = _functionBody(script, 'main');
    expect(body, contains('return 2'));
    expect(script, contains('raise SystemExit(main())'));
    // отказ называет актуальный источник текста
    expect(body, contains('db_load_texts.py'));
    expect(body, contains('description'));
  });

  test('путь удалённого каталога в отказе собран конкаменацией', () {
    // Иначе отказ является своей же находкой для стража записи: литеральная
    // пара в файле роняет сельфтест (тот же приём, что в verify_db_texts.py).
    final body = _functionBody(script, 'main');
    expect(body, contains('removed_dir'));
    expect(body, contains('"content/*/*/" + "text" + "/"'));
  });

  test('маркеров записи файлов в коде нет ни в одной функции', () {
    // Проверка идёт по ВСЕМУ коду модуля, а не по списку известных функций:
    // новая функция записи не должна проходить мимо гейта.
    final code = _codeOnly(script);
    for (final marker in kWriteMarkers) {
      expect(
        code.contains(marker),
        isFalse,
        reason: 'в коде остался маркер записи $marker',
      );
    }
  });

  test('страж сельфтеста знает каждый маркер записи', () {
    final guard = _functionBody(script, '_selftest');
    for (final marker in kWriteMarkers) {
      expect(guard, contains('"$marker"'),
          reason: 'страж обязан ловить возврат $marker');
    }
  });

  test('сельфтест проверяет код отказа и живой разбор исходника', () {
    final selftest = _functionBody(script, '_selftest');
    expect(selftest, contains('!= 2'));
    expect(selftest, contains('parse_sections(STUB_SOURCE)'));
  });

  test('сельфтест подключён в verify.sh', () {
    expect(verify, contains('tool/parse_ekskursiya.py --selftest'));
  });
}
