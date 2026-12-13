// AU-X5: страж инварианта справочника каталога.
//
// `regionById`/`regionOfLocation` бросают `StateError('Bad state:
// No element')` на id вне каталога — это был единственный источник такой
// ошибки в коде приложения. Потребители с ВНЕШНИМ id (URL, хранилище,
// индекс поиска, ответ БД, путь кешированного ассета) обязаны идти через
// безопасные варианты `*OrNull`. Этот тест не даёт добавить НОВЫЙ
// непроверенный вызов: каждый оставшийся адресован файлом с причиной,
// почему его id всегда из каталога.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Файлы с оставшимися прямыми обращениями и причина, почему их id
/// гарантированно из каталога.
const Map<String, String> kAllowedCallSites = {
  'lib/features/map/presentation/widgets/map_widget.dart':
      'id виджета санитизирован роутером (?island=) и guarded '
      'kLocationIds.contains выше; regionOf зовётся только с ключами '
      'каталога (_configuredIslandKey/_effectiveIslandId)',
  'lib/features/navigation/presentation/tree_navigation_sheet.dart':
      'entry.id записи локации из поискового индекса, а индекс строится '
      'строго по kLocationIds',
  'lib/features/home/presentation/widgets/region_switcher.dart':
      'regionId приходит из чипов регионов, то есть из kRegionIds',
};

/// Сам справочник: определения функций и `locationAssetBase`.
const String kCatalogSource =
    'lib/features/content/models/region_catalog.dart';

void main() {
  group('обращения к справочнику каталога', () {
    test('новый непроверенный вызов regionById/regionOfLocation не проходит', () {
      final offenders = <String>[];

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final rel = entity.path.split(Platform.pathSeparator).join('/');
        if (rel == kCatalogSource) continue;

        final lines = File(entity.path).readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final code = lines[i].split('//').first;
          if (!code.contains('regionOfLocation(') &&
              !code.contains('regionById(')) {
            continue;
          }
          // Безопасные варианты — не обращения.
          if (code.contains('OrNull')) continue;
          if (!kAllowedCallSites.containsKey(rel)) {
            offenders.add('$rel:${i + 1}: $code');
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'Новое обращение к справочнику без безопасного варианта или '
            'без адресованной причины в kAllowedCallSites. Внешний id даёт '
            "StateError('Bad state: No element') — AU-X5.",
      );
    });

    test('адреса белого списка существуют', () {
      for (final path in kAllowedCallSites.keys) {
        expect(File(path).existsSync(), isTrue, reason: path);
      }
    });
  });
}