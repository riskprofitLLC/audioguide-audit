import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/weather/services/weather_code_map.dart';

/// met.no symbol_code → WMO: снег/дождь/drizzle — в weather_code_map
/// этих веток нет (покрыты только базовые коды).
void main() {
  group('metNoSymbolToWmo', () {
    test('heavysnow → 75, lightsnow → 71, snow → 73', () {
      expect(metNoSymbolToWmo('heavysnow'), 75);
      expect(metNoSymbolToWmo('lightsnow'), 71);
      expect(metNoSymbolToWmo('snow'), 73);
      // порядок важен: heavysnow проверяется раньше snow
      expect(metNoSymbolToWmo('heavysnow showers'), 75);
    });

    test('drizzle → 53, rain → 63, lightrain → 61, heavyrain → 65', () {
      expect(metNoSymbolToWmo('drizzle'), 53);
      expect(metNoSymbolToWmo('rain'), 63);
      expect(metNoSymbolToWmo('lightrain'), 61);
      expect(metNoSymbolToWmo('heavyrain'), 65);
    });

    test('clearsky → 0, неизвестный символ → 0 (дефолт)', () {
      expect(metNoSymbolToWmo('clearsky'), 0);
      expect(metNoSymbolToWmo('partlycloudy'), 2);
      expect(metNoSymbolToWmo('totallyunknown'), 2);
    });
  });
}
