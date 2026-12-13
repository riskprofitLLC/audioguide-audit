// Тесты съёмной инструментации карты (AU-X5).

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/services/map_trace.dart';

void main() {
  group('mapTraceFlagFromUri', () {
    test('trace=1 в query включает', () {
      expect(mapTraceFlagFromUri(Uri.parse('https://x.test/map?trace=1')), isTrue);
    });

    test('trace=1 во фрагменте хеш-роутинга включает', () {
      expect(
        mapTraceFlagFromUri(Uri.parse('https://x.test/#/map?trace=1')),
        isTrue,
      );
    });

    test('другие значения и отсутствие параметра не включают', () {
      expect(mapTraceFlagFromUri(Uri.parse('https://x.test/#/map')), isFalse);
      expect(
        mapTraceFlagFromUri(Uri.parse('https://x.test/#/map?trace=0')),
        isFalse,
      );
      expect(
        mapTraceFlagFromUri(Uri.parse('https://x.test/#/map?lang=en')),
        isFalse,
      );
      expect(
        mapTraceFlagFromUri(Uri.parse('https://x.test/?lang=en#/map?trace=1')),
        isTrue,
      );
    });

    test('фрагмент без query не роняет разбор', () {
      expect(mapTraceFlagFromUri(Uri.parse('https://x.test/#/poi/poi-06')),
          isFalse);
    });
  });

  group('mapTraceEnabled', () {
    setUp(debugResetMapTraceForTests);

    test('по умолчанию выключена (флаг сборки не задан)', () {
      // Сборка тестов идёт без --dart-define=PI_MAP_TRACE, а flutter test
      // выполняется не на web — значит флаг адреса не читается вовсе.
      expect(mapTraceEnabled, isFalse);
    });

    test('логгеры трассировки молчат при выключенном флаге', () {
      // Поведение не меняется: вызовы должны быть безопасны и тихи.
      expect(() => mapTraceStep('tap:enter'), returnsNormally);
      expect(() => mapTraceError('tap:x', StateError('No element'),
          StackTrace.current), returnsNormally);
    });
  });
}