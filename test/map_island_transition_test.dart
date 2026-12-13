// TASK L: решения плавного перехода карты между локациями.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/map/services/map_island_transition.dart';

void main() {
  group('useSoftIslandSwitch', () {
    test('живая карта с оверлеями и без подсветки — мягкий путь', () {
      expect(
        useSoftIslandSwitch(
          controllerAlive: true,
          overlaysAdded: true,
          hasHighlight: false,
        ),
        isTrue,
      );
    });

    test('карта ещё не создана — полный путь', () {
      expect(
        useSoftIslandSwitch(
          controllerAlive: false,
          overlaysAdded: true,
          hasHighlight: false,
        ),
        isFalse,
      );
    });

    test('оверлеи не добавлены — полный путь', () {
      expect(
        useSoftIslandSwitch(
          controllerAlive: true,
          overlaysAdded: false,
          hasHighlight: false,
        ),
        isFalse,
      );
    });

    test('подсветка точки или маршрута — полный путь (нужна перекраска)', () {
      expect(
        useSoftIslandSwitch(
          controllerAlive: true,
          overlaysAdded: true,
          hasHighlight: true,
        ),
        isFalse,
      );
    });
  });

  group('shouldAnimateCameraToFit', () {
    test('fit посчитан под другую локацию — подлёт', () {
      expect(
        shouldAnimateCameraToFit(
          mapAlive: true,
          fitReady: true,
          fittedIsland: 'bay',
          islandId: 'gemiler',
        ),
        isTrue,
      );
    });

    test('fit уже под текущую локацию — подлёт не нужен', () {
      expect(
        shouldAnimateCameraToFit(
          mapAlive: true,
          fitReady: true,
          fittedIsland: 'gemiler',
          islandId: 'gemiler',
        ),
        isFalse,
      );
    });

    test('fit не посчитан или карта мертва — подлёта нет', () {
      expect(
        shouldAnimateCameraToFit(
          mapAlive: false,
          fitReady: true,
          fittedIsland: 'bay',
          islandId: 'gemiler',
        ),
        isFalse,
      );

      expect(
        shouldAnimateCameraToFit(
          mapAlive: true,
          fitReady: false,
          fittedIsland: null,
          islandId: 'gemiler',
        ),
        isFalse,
      );
    });
  });

  group('isRegionChange (смена региона — шторка + новый стиль)', () {
    String regionOf(String id) => {
      'bay': 'fethiye', 'gemiler': 'fethiye',
      'coast': 'lykia', 'kekova': 'lykia',
      'antalya': 'pamphylia',
    }[id] ?? 'unknown';

    test('локация внутри региона — не смена региона', () {
      expect(
        isRegionChange(
          configuredIslandId: 'bay',
          nextIslandId: 'gemiler',
          regionOf: regionOf,
        ),
        isFalse,
      );
    });

    test('другая локация другого региона — смена региона', () {
      expect(
        isRegionChange(
          configuredIslandId: 'gemiler',
          nextIslandId: 'kekova',
          regionOf: regionOf,
        ),
        isTrue,
      );
    });

    test('та же локация — не смена', () {
      expect(
        isRegionChange(
          configuredIslandId: 'bay',
          nextIslandId: 'bay',
          regionOf: regionOf,
        ),
        isFalse,
      );
    });
  });

  group('SwitchGeneration (быстрые тапы A→B→C, побеждает последний)', () {
    test('каждый старт увеличивает gen, устаревший gen не current', () {
      final g = SwitchGeneration();

      final a = g.next();
      final b = g.next();
      final c = g.next();

      expect(g.isCurrent(a), isFalse);
      expect(g.isCurrent(b), isFalse);
      expect(g.isCurrent(c), isTrue, reason: 'последний тап (C) побеждает');
    });

    test('возврат A→B→A: финальный gen — последний вызов', () {
      final g = SwitchGeneration();

      g.next(); // A
      g.next(); // B
      final a2 = g.next(); // A снова

      expect(g.isCurrent(a2), isTrue);
      expect(g.current, 3);
    });
  });

  group('isStaleRegionSwitch (устаревший колбэк после await)', () {
    test('быстрые тапы A→B→C: колбэк стиля B устарел, колбэк C актуален', () {
      final g = SwitchGeneration();

      g.next(); // A
      final b = g.next(); // B — его стиль грузится
      final c = g.next(); // C — тапнули, пока стиль B ещё грузился

      // onStyleLoaded от промежуточного стиля B после await видит
      // смену поколения и не трогает шторку/камеру.
      expect(isStaleRegionSwitch(g, b, mounted: true), isTrue);
      expect(isStaleRegionSwitch(g, c, mounted: true), isFalse);
    });

    test('разmounted виджет — колбэк устарел при любом поколении', () {
      final g = SwitchGeneration();
      final gen = g.next();

      expect(isStaleRegionSwitch(g, gen, mounted: false), isTrue);
      expect(isStaleRegionSwitch(g, gen, mounted: true), isFalse);
    });
  });
}
