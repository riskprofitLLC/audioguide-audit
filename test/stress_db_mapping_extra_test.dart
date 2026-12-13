import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/admin/services/rich_text_model.dart';
import 'package:island_guide/features/admin/services/stress_db_mapping.dart';
import 'package:island_guide/features/admin/services/stress_db_service.dart';

/// Ветки маппинга БД ударений, которых нет в admin_stress_db_mapping_test:
/// синий маркер в stripStressMarkers, поиск слова по вхождениям
/// (первое вхождение — часть большего слова), конец диапазона по длине слова.
void main() {
  group('stripStressMarkers — синий маркер', () {
    test('++**x**++ снимается до x', () {
      expect(stripStressMarkers('слово ++**удар**++ конец'), 'слово удар конец');
    });

    test('незакрытый синий маркер восстанавливается буквально', () {
      expect(stripStressMarkers('текст ++**незакрыто'), contains(kBlueOpen));
    });
  });

  group('stressSpansFromPlaces — поиск по вхождениям', () {
    StressPlace place(String word, int sentence, {String? letter, StressColor color = StressColor.red}) =>
        StressPlace(
          word: word,
          island: 'fethiye',
          poi: 'gemiler/poi-01',
          sentence: sentence,
          color: color,
          letter: letter,
        );

    test('первое вхождение — часть большего слова, берётся следующее', () {
      // «остров» внутри «островок» не засчитывается, засчитывается отдельное «остров»
      const plain = 'Островок и остров тут.';
      final spans = stressSpansFromPlaces(plain, [place('остров', 1)]);
      expect(spans, hasLength(1));
      final s = spans.single;
      expect(plain.substring(s.start, s.end), 'остров');
      expect(s.start, plain.indexOf(' остров') + 1);
    });

    test('слово не найдено — спан не создаётся', () {
      final spans = stressSpansFromPlaces('короткий текст.', [place('нет', 1)]);
      expect(spans, isEmpty);
    });

    test('номер предложения не найден — спан не создаётся', () {
      final spans = stressSpansFromPlaces('текст.', [place('текст', 99)]);
      expect(spans, isEmpty);
    });

    test('без буквы — диапазон по всей длине слова', () {
      const plain = 'Наш остров красив.';
      final spans = stressSpansFromPlaces(plain, [place('остров', 1)]);
      final s = spans.single;
      expect(plain.substring(s.start, s.end), 'остров');
      expect(s.end - s.start, 'остров'.length);
    });

    test('буква не в слове — диапазон всего слова', () {
      const plain = 'Наш остров красив.';
      final spans = stressSpansFromPlaces(plain, [place('остров', 1, letter: 'я')]);
      final s = spans.single;
      expect(s.end - s.start, 'остров'.length);
    });

    test('синяя метка — blue-спан', () {
      const plain = 'Синее слово тут.';
      final spans = stressSpansFromPlaces(plain, [place('слово', 1, color: StressColor.blue)]);
      expect(spans.single.blue, isTrue);
      expect(spans.single.red, isFalse);
    });
  });
}
