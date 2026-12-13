import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/admin/services/sentence_numbering.dart';

/// Граничные случаи нумерации: пустой текст, обратный проход по строке
/// (b-- при снятии пробелов), подсчёт placeholder'ов в valueOffsetToClean.
void main() {
  group('sentenceNumberAt / границы', () {
    test('пустой текст — номер 1', () {
      expect(sentenceNumberAt('', 0), 1);
      final sentences = parseSentences('');
      expect(sentences, isEmpty);
    });

    test('offset за последним предложением — номер последнего', () {
      final plain = 'Первое. Второе.';
      final sentences = parseSentences(plain);
      expect(sentences.last.number, 2);
      expect(sentenceNumberAt(plain, plain.length), 2);
    });
  });

  group('valueOffsetToClean — подсчёт placeholder’ов', () {
    test('offset после двух номеров вычитает оба placeholder', () {
      // injectSentenceNumbers вставляет kNumberPlaceholder перед каждым предложением
      final numbered = injectSentenceNumbers('Раз. Два.');
      // чистый текст 'Раз. Два.' длиной 9; в значении перед 'Два.' стоят 3 placeholder'а
      final clean = valueOffsetToClean(numbered, numbered.length);
      expect(clean, 9);
    });

    test('offset 0 → 0', () {
      expect(valueOffsetToClean('abc', 0), 0);
    });

    test('offset за пределами строки клампится', () {
      expect(valueOffsetToClean('abc', 100), 3);
    });
  });
}
