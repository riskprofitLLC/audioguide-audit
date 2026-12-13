// Тесты контракта платформенных заглушек карты (нативные
// платформы): блокировка ввода карты, сдвиг контролов и запрос фич
// там делаются плагином/CSS, поэтому Dart-стороны обязаны быть
// тихими no-op'ами.
//
// Тест фиксирует это явно: если кто-то начнёт тащить web-логику
// (`window.__maplibreMaps`) в общий код, сборка/поведение натива
// сломаются — здесь это видно сразу.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/services/map_controls_shift.dart';
import 'package:island_guide/features/map/services/map_feature_query.dart';
import 'package:island_guide/features/map/services/map_input_lock.dart';

void main() {
  group('блокировка ввода карты', () {
    test('acquire/release — тишина (модальный барьер шита и так глушит)',
        () {
      expect(() => acquireMapInputLock(), returnsNormally);
      expect(() => releaseMapInputLock(), returnsNormally);
    });

    test('парные вызовы не накапливаются', () {
      // Натив не держит счётчик: несколько шторок подряд не должны
      // «заедать» жест.
      for (var i = 0; i < 5; i++) {
        acquireMapInputLock();
      }

      for (var i = 0; i < 5; i++) {
        releaseMapInputLock();
      }

      expect(() => releaseMapInputLock(), returnsNormally);
    });

    test('превью-помечения и глушение канваса — no-op', () {
      expect(() => tagPreviewMapInstance(), returnsNormally);
      expect(() => disablePreviewCanvasPointerEvents(), returnsNormally);
    });
  });

  group('сдвиг контролов', () {
    test('applyMapControlsTopShift не бросает на любой величине', () {
      for (final px in [0.0, 52.0, 118.0, -1.0]) {
        expect(() => applyMapControlsTopShift(px), returnsNormally);
      }
    });
  });

  group('запрос фич в точке', () {
    test('натив отдаёт пустой список — тапы резолвит плагин', () async {
      final result = await queryMapFeaturesAtPoint(10, 20, ['poi-balls']);

      expect(result, isEmpty);
    });
  });
}