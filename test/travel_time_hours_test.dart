import 'package:flutter/material.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/utils/travel_time.dart';
import 'package:island_guide/l10n/app_localizations.dart';

/// Ветви часов: «1 ч» при ровном остатке и «1 ч 20 мин» —
/// в основном travel_time_test этих случаев нет.
void main() {
  group('travelTimeLabel — часы', () {
    test('ровно 1 час — «1 ч» без минут', () {
      // 4 км/ч: 4000 м = ровно 60 мин
      expect(travelTimeLabel(4000), '1 ч');
    });

    test('ровно 2 часа — «2 ч»', () {
      expect(travelTimeLabel(8000), '2 ч');
    });

    test('1 час 20 минут — «1 ч 20 мин»', () {
      // 4 км/ч: 5333 м ≈ 80 мин
      expect(travelTimeLabel(5333.3), '1 ч 20 мин');
    });

    test('меньше часа — минуты', () {
      expect(travelTimeLabel(1000), '15 мин');
    });
  });

  group('travelTimeLabelL10n — часы', () {
    late AppLocalizations l10n;

    setUp(() async {
      l10n = await AppLocalizations.delegate.load(const Locale('ru'));
    });

    test('ровный час — только часы', () {
      expect(travelTimeLabelL10n(l10n, 4000), l10n.timeHours(1));
    });

    test('час с остатком — часы и минуты', () {
      expect(
        travelTimeLabelL10n(l10n, 5333.3),
        l10n.timeHoursMinutes(1, 20),
      );
    });

    test('на воде — своя скорость', () {
      // 8 км/ч: 8000 м = 60 мин = «1 ч»
      expect(travelTimeLabel(8000, isBoat: true), '1 ч');
      // пешком те же 8 км — 2 ч
      expect(travelTimeLabel(8000), '2 ч');
    });
  });
}
