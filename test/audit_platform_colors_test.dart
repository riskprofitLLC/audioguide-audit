// Согласованность цветов «вне зеркала» с палитрой приложения
// (promts/sonnet.md, A1/A5): превью ссылок в мессенджерах и фон
// окна до первой отрисовки Flutter должны совпадать с ролями,
// иначе пользователь видит вспышку чужого цвета.
//
// Аудит нашёл два таких расхождения:
//   * web/index.html — тёмная theme-color была синей #0B1B26 от
//     старой «ночной» палитры вместо поверхности тёмной темы;
//   * Android colors.xml — бумага окна #F7F2E7 от «Ликийского
//     дневника» вместо chart #FAF8F2, а ночь не имела своей.
//
// Тест читает файлы с диска и сверяет с AppPalette — регрессия
// ловится без ручного осмотра.


import 'package:flutter/material.dart' show Color;
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';

import 'support/repo_file.dart';

String _hex(Color color) {
  final argb = color.toARGB32();

  return '#'
      '${((argb >> 16) & 0xFF).toRadixString(16).padLeft(2, '0')}'
      '${((argb >> 8) & 0xFF).toRadixString(16).padLeft(2, '0')}'
      '${(argb & 0xFF).toRadixString(16).padLeft(2, '0')}'
      .toUpperCase();
}

void main() {
  group('web/index.html', () {
    late String html;

    setUp(() {
      html = readRepoFile('web/index.html');
    });

    test('светлая theme-color — поверхность светлой темы', () {
      expect(
        html,
        contains('<meta name="theme-color" content="${_hex(AppPalette.light.surface)}" '
            'media="(prefers-color-scheme: light)">'),
      );
    });

    test('тёмная theme-color — поверхность тёмной темы', () {
      // Было #0B1B26 (синяя ночь) — конфликтовало с палитрой ночи.
      expect(
        html,
        contains('<meta name="theme-color" content="${_hex(AppPalette.dark.surface)}" '
            'media="(prefers-color-scheme: dark)">'),
      );
    });

    test('страница объявляет русский язык (a11y)', () {
      expect(html, contains('<html lang="ru">'));
    });

    test('масштабирование страницы не заблокировано', () {
      // maximum-scale/user-scalable=no блокировали зум на телефоне.
      expect(html, isNot(contains('maximum-scale')));
      expect(html, isNot(contains('user-scalable=no')));
    });
  });

}
