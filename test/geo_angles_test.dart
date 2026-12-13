// Углы с переходом через север (D2, замечания Sonnet).
//
// Единая реализация для карты (дребезг дистанции, троттлинг
// course-up, чип ближайшей точки) и навигатора по маршруту:
// раньше было три копии, которые могли разъезжаться. Ошибка в
// переходе 350° → 10° тихая — компас/стрелки начинают «прыгать».

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/utils/geo_angles.dart';

void main() {
  group('angleBetween', () {
    test('без перехода через север', () {
      expect(angleBetween(10, 40), 30);

      expect(angleBetween(40, 10), 30);
    });

    test('переход через север — короткая дуга', () {
      expect(angleBetween(350, 10), 20);

      expect(angleBetween(10, 350), 20);
    });

    test('противоположные направления — 180', () {
      expect(angleBetween(0, 180), 180);

      expect(angleBetween(90, 270), 180);
    });

    test('больше полного оборота — приводится по модулю', () {
      expect(angleBetween(370, 10), 0);

      expect(angleBetween(-10, 10), 20);
    });

    test('совпадающие направления — 0', () {
      expect(angleBetween(123, 123), 0);
    });

    // Эталонные абсолютные значения: качественные проверки выше не видят
    // мутанта порога короткой дуги (`diff > 90` вместо `diff > 180`) —
    // все прежние тесты на нём зелёные, хотя угол 110° превращался в 250°.
    test('эталон: дуга больше четверти оборота остаётся короткой', () {
      expect(angleBetween(120, 10), closeTo(110, 1e-9));

      expect(angleBetween(10, 120), closeTo(110, 1e-9));

      expect(angleBetween(100, 10), closeTo(90, 1e-9));

      expect(angleBetween(0, 179), closeTo(179, 1e-9));

      expect(angleBetween(181, 0), closeTo(179, 1e-9));

      expect(angleBetween(-170, 170), closeTo(20, 1e-9));
    });

    test('эталон: симметрия и границы диапазона', () {
      expect(angleBetween(45.5, 200.25), closeTo(154.75, 1e-9));

      expect(angleBetween(200.25, 45.5), closeTo(154.75, 1e-9));

      expect(angleBetween(359.5, 0.5), closeTo(1.0, 1e-9));

      expect(angleBetween(-350, -190), closeTo(160.0, 1e-9));
    });
  });

  group('anglesWithin', () {
    test('внутри допуска, включая переход через север', () {
      expect(anglesWithin(350, 10, 25), isTrue);
    });

    test('на границе допуска — строго меньше', () {
      expect(anglesWithin(0, 20, 20), isFalse);

      expect(anglesWithin(0, 19.9, 20), isTrue);
    });

    test('вне допуска', () {
      expect(anglesWithin(0, 90, 25), isFalse);
    });

    // Эталоны anglesWithin: мутант порога короткой дуги даёт здесь ложное
    // «вне допуска» (250° вместо 110°) и ломает троттлинг course-up.
    test('эталон: допуск на дуге больше четверти оборота', () {
      expect(anglesWithin(120, 10, 115), isTrue);

      expect(anglesWithin(120, 10, 110), isFalse);

      expect(anglesWithin(-170, -60, 115), isTrue);

      expect(anglesWithin(-170, -60, 110), isFalse);
    });

    test('эталон: допуск через север на границе', () {
      expect(anglesWithin(350, 10, 20), isFalse);

      expect(anglesWithin(350, 10, 20.5), isTrue);

      expect(anglesWithin(-10, -30, 20), isFalse);

      expect(anglesWithin(-10, -30, 21), isTrue);
    });
  });
}
