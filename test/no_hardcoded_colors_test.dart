import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/russian_literal_scanner.dart';

/// Страж тёмной темы (D1, замечания Sonnet): в UI-слое
/// (lib/**/presentation + lib/core/widgets) запрещены прямые
/// СВЕТЛЫЕ константы AppColors — только роли AppPalette.of(context)
/// либо осознанно-постоянные роли над контентом (onScrim, scrimDark,
/// scrimInk, accentOn, map*-константы, signal).
///
/// Осознанные постоянные роли НЕ в запрещённом списке: onScrim,
/// scrimDark, scrimInk, accentOn, redText, blueText, alertTint,
/// alertInk и map*-константы — они описывают содержимое (фото, карта,
/// ударные выделения текста), а не тему экрана, и не переворачиваются
/// ночной темой.
///
/// ink/card/sand/sandLight/chart/onSurface/onSurfaceMuted —
/// светло-тематические значения: в ночной теме чернильный текст на
/// тёмном фоне шторок почти не виден. Нарушение = ошибка со списком.
void main() {
  test('в UI-слое нет прямых светлых AppColors (только палитра)', () {
    // Файлы, которым разрешено нарушать правило (осознанный белый
    // список). Пока пуст: миграция D1 завершена, страж держит её.
    const whitelist = <String>{
      // 'lib/features/…/example.dart',
    };

    final libDir = Directory('lib');

    // «Сырые» светлые/темо-зависимые константы: в ночной теме
    // чернильный текст на тёмном фоне шторок почти не виден.
    // Роли палитры (AppPalette.of) — единственный источник.
    final forbidden = RegExp(
      r'AppColors\.(ink|card|sand|sandLight|chart|onSurface|onSurfaceMuted'
      r'|depth|depthDark|brandPrimary|brandAccent|shoal'
      r'|outline|outlineStrong|outlineVariant|surfaceVariant'
      r'|success|warning|error|errorContainer|signal|signalDark)\b',
    );

    final files = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) {
          final path = file.path.replaceAll('\\', '/');

          if (whitelist.contains(path)) {
            return false;
          }

          return path.contains('/presentation/') ||
              path.startsWith('lib/core/widgets/');
        })
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    final violations = <String>[];

    for (final file in files) {
      final rel = file.path.replaceAll('\\', '/');

      // Комментарии вырезаются сканером строк (а не indexOf('//')):
      // '//' внутри строкового литерала ('https://…') — не комментарий.
      final stripped = stripComments(file.readAsStringSync());
      final lines = stripped.split('\n');
      final rawLines = file.readAsLinesSync();

      for (var i = 0; i < lines.length; i++) {
        final code = lines[i];

        // Единственный санкционированный мост «роль → строка
        // MapLibre»: mapHex(...) в слоях карты и легенде.
        if (code.contains('mapHex(')) {
          continue;
        }

        if (forbidden.hasMatch(code)) {
          violations.add('$rel:${i + 1}: ${rawLines[i].trim()}');
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'Прямые светлые AppColors в UI — мигрировать на '
          'AppPalette.of(context) (или осознанную постоянную роль '
          'scrimInk/onScrim поверх фото) и/или добавить файл в '
          'белый список теста:\n'
          '${violations.join('\n')}',
    );
  });

// V3 audit-code2: страж был слеп к СЫРЫМ hex-литералам строк MapLibre
// (forbidden-regexp матчил только обращения AppColors.<роль>, а любая
// строка с mapHex( пропускалась целиком). Нарушение уже существовало:
// белое кольцо маркера пользователя было литералом '#ffffff'.
//
// Единственные осознанные исключения:
//   * offline_map_style.dart — палитра стиля как данные (документировано);
//   * mapHex(...) — санкционированный мост «роль -> строка MapLibre»;
//   * mapTransparentColor — прозрачная заливка с альфой (mapHex её
//     не выражает), объявлена одним литералом в map_layer_expressions.
test('в слоях карты нет сырых hex-литералов вне белого списка', () {
  const whitelist = <String>{
    'lib/features/map/config/offline_map_style.dart',
    'lib/features/map/services/map_layer_expressions.dart',
  };

  final hexLiteral = RegExp(r"'#[0-9a-fA-F]{3,8}'");

  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.replaceAll('\\', '/').endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final violations = <String>[];

  for (final file in files) {
    final rel = file.path.replaceAll('\\', '/');

    if (whitelist.contains(rel)) continue;

    final stripped = stripComments(file.readAsStringSync());
    final lines = stripped.split('\n');
    final rawLines = file.readAsLinesSync();

    for (var i = 0; i < lines.length; i++) {
      final code = lines[i];

      if (code.contains('mapHex(')) continue;

      if (hexLiteral.hasMatch(code)) {
        violations.add('$rel:${i + 1}: ${rawLines[i].trim()}');
      }
    }
  }

  expect(
    violations,
    isEmpty,
    reason: 'Сырой hex в строках MapLibre — заменить на роль '
        'AppColors.mapHex(...) (или mapTransparentColor для альфы) '
        'и/или добавить файл в белый список теста:\n'
        '${violations.join('\n')}',
  );
});
}
