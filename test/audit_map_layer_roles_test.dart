// Страж ролей в слоях карты (promts/sonnet.md, A3): цвета слоёв
// maplibre берутся из палитры через AppColors.mapHex, а не копиями
// строковых литералов — раньше '#1668A8' в кластере и '#ffffff' в
// пяти местах расходились с ролями при правке палитры.
//
// Тест читает исходник слоёв и требует: каждый hex-литерал либо
// выражен через роль, либо перечислен в осознанном белом списке с
// объяснением. Прозрачность ('#00000000') остаётся литералом
// намеренно: mapHex отбрасывает альфу.

import 'dart:io';

import 'package:flutter/material.dart' show Color;
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';

void main() {
  test('слои карты: hex-литералы только из осознанного списка', () {
    final file = File(
      'lib/features/map/presentation/widgets/map_layers.dart',
    );

    final lines = file.readAsLinesSync();

    // Осознанные исключения — с причиной.
    const allowed = <String, String>{
      "'#00000000'":
          'прозрачная заливка: mapHex отбрасывает альфу, роль не выразить',
    };

    final violations = <String>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];

      // Упоминания в документации и комментариях допустимы.
      final code = line.contains('//') ? line.substring(0, line.indexOf('//')) : line;

      for (final literal in RegExp(r"'#[0-9A-Fa-f]{3,8}'").allMatches(code)) {
        final value = literal.group(0)!;

        if (!allowed.containsKey(value)) {
          violations.add('${file.path}:${i + 1}: $value');
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'цвета слоёв брать через AppColors.mapHex(роль), '
          'не литералами',
    );
  });

  test('белый обводок/гало — роль onScrim', () {
    // Аудит заменил пять литералов '#ffffff' на эту роль.
    expect(AppColors.mapHex(AppColors.onScrim), '#FFFFFF');
  });

  test('кластерный кружок — тот же цвет, что шарик POI', () {
    // Аудит заменил литерал '#1668A8' на роль mapPoi.
    expect(AppColors.mapHex(AppColors.mapPoi), '#1668A8');
  });

  test('mapHex даёт ВЕРХНИЙ регистр и отбрасывает альфу', () {
    // Контракт моста «роль → строка MapLibre»: тесты и логи сверяют
    // hex построчно.
    expect(AppColors.mapHex(const Color(0xFF19617B)), '#19617B');
    // Альфа отбрасывается: прозрачный вариант даёт ту же строку.
    expect(AppColors.mapHex(const Color(0x0019617B)), '#19617B');
  });
}