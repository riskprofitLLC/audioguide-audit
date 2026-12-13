// Тесты чистого решения «включена ли трассировка карты» (map_trace.dart).

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/services/map_trace.dart';

void main() {
  group('resolveMapTrace', () {
    test('флаг сборки включает трассировку всегда', () {
      expect(
        resolveMapTrace(compileTime: true, isWeb: false, base: null),
        isTrue,
      );
      expect(
        resolveMapTrace(compileTime: true, isWeb: true, base: null),
        isTrue,
      );
    });

    test('не web и без флага сборки — выключена', () {
      expect(
        resolveMapTrace(compileTime: false, isWeb: false, base: null),
        isFalse,
      );
    });

    test('web: trace=1 в query включает', () {
      expect(
        resolveMapTrace(
          compileTime: false,
          isWeb: true,
          base: Uri.parse('https://x.test/map?trace=1'),
        ),
        isTrue,
      );
    });

    test('web: trace=1 во фрагменте хеш-роутинга включает', () {
      expect(
        resolveMapTrace(
          compileTime: false,
          isWeb: true,
          base: Uri.parse('https://x.test/#/map?trace=1'),
        ),
        isTrue,
      );
    });

    test('web: без trace — выключена', () {
      expect(
        resolveMapTrace(
          compileTime: false,
          isWeb: true,
          base: Uri.parse('https://x.test/#/map'),
        ),
        isFalse,
      );
    });

    test('web: null-адрес — выключена, без исключения', () {
      expect(
        resolveMapTrace(compileTime: false, isWeb: true, base: null),
        isFalse,
      );
    });
  });
}
