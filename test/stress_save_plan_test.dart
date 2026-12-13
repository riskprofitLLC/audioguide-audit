// TASK N2: план записи мест ударений при сохранении точки.
// Явно убранное выделение удаляется, несопоставленное с текстом место
// (правка текста, дрейф «ё», дефис, перенос) — не удаляется молча.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/admin/services/rich_text_model.dart';
import 'package:island_guide/features/admin/services/stress_db_mapping.dart';
import 'package:island_guide/features/admin/services/stress_db_service.dart';

// Второе предложение намеренно без «ё»: в БД слово места осталось с
// «ё» — это и есть известный дрейф (gemiler poi-10/poi-11).
const _text = 'Поднимите глаза к самой высокой точке острова. '
    'Здание защищенное от ветра.';

StressPlace _place(
  String word,
  int sentence, {
  StressColor color = StressColor.red,
  String? letter,
}) =>
    StressPlace(
      word: word,
      island: 'gemiler',
      poi: 'poi-02',
      sentence: sentence,
      color: color,
      letter: letter,
    );

RichSpan _letterSpan(String plain, String word, String letter) {
  final start = plain.indexOf(word);
  return RichSpan(
    start + word.indexOf(letter),
    start + word.indexOf(letter) + 1,
    bold: true,
    italic: false,
    red: true,
    blue: false,
  );
}

void main() {
  group('planStressSave', () {
    test('совпавшее место только перезаписывается (upsert), не удаляется', () {
      final spans = [_letterSpan(_text, 'высокой', 'ы')];

      final plan = planStressSave(
        plain: _text,
        spans: spans,
        savedPlaces: [_place('высокой', 1, letter: 'ы')],
        island: 'gemiler',
        poi: 'poi-02',
        lang: 'ru-RU',
      );

      expect(plan.toUpsert.map((p) => p.key), ['gemiler/poi-02#высокой#1#red']);
      expect(plan.toDelete, isEmpty);
      expect(plan.unmatched, isEmpty);
      expect(plan.needsConfirmation, isFalse);
    });

    test('явно убранная окраска удаляется: слово есть в тексте', () {
      final plan = planStressSave(
        plain: _text,
        spans: const [],
        savedPlaces: [_place('высокой', 1, letter: 'ы')],
        island: 'gemiler',
        poi: 'poi-02',
        lang: 'ru-RU',
      );

      expect(plan.toDelete.map((p) => p.key), ['gemiler/poi-02#высокой#1#red']);
      expect(plan.unmatched, isEmpty);
      expect(plan.needsConfirmation, isFalse);
    });

    test('несопоставленное место НЕ удаляется молча', () {
      // Слово места в тексте нет (его переписали) — удаление без
      // подтверждения потеряло бы ударение.
      final plan = planStressSave(
        plain: _text,
        spans: const [],
        savedPlaces: [_place('двадцатьтридцать', 1)],
        island: 'gemiler',
        poi: 'poi-02',
        lang: 'ru-RU',
      );

      expect(plan.toDelete, isEmpty);
      expect(plan.unmatched.map((p) => p.word), ['двадцатьтридцать']);
      expect(plan.needsConfirmation, isTrue);
    });

    test('дрейф «ё» не приводит к потере места', () {
      // В БД слово с «ё», в тексте его потеряли — место несопоставленное,
      // но остаётся в БД до решения владельца.
      final plan = planStressSave(
        plain: _text,
        spans: const [],
        savedPlaces: [_place('защищённое', 2, letter: 'ё')],
        island: 'gemiler',
        poi: 'poi-02',
        lang: 'ru-RU',
      );

      expect(plan.toDelete, isEmpty);
      expect(plan.unmatched.map((p) => p.word), ['защищённое']);
    });

    test('убранное и несопоставленное места разделяются в одном плане', () {
      final plan = planStressSave(
        plain: _text,
        spans: const [],
        savedPlaces: [
          _place('высокой', 1),
          _place('защищённое', 2),
          _place('острова', 1),
        ],
        island: 'gemiler',
        poi: 'poi-02',
        lang: 'ru-RU',
      );

      expect(plan.toDelete.map((p) => p.word), ['высокой', 'острова']);
      expect(plan.unmatched.map((p) => p.word), ['защищённое']);
    });

    test('смена цвета удаляет прежнее место и пишет новое', () {
      // Синий спан на букве «ы» слова «высокой».
      final start = _text.indexOf('высокой');
      final span = RichSpan(
        start + 3,
        start + 4,
        bold: true,
        italic: false,
        red: false,
        blue: true,
      );

      final plan = planStressSave(
        plain: _text,
        spans: [span],
        savedPlaces: [_place('высокой', 1)],
        island: 'gemiler',
        poi: 'poi-02',
        lang: 'ru-RU',
      );

      expect(plan.toUpsert.single.color, StressColor.blue);
      expect(plan.toDelete.map((p) => p.key), ['gemiler/poi-02#высокой#1#red']);
    });
  });

  group('unmatchedStressPlaces / locatePlaceWord', () {
    test('находит слово по границам и номеру предложения', () {
      expect(locatePlaceWord(_text, _place('острова', 1)), greaterThan(-1));
    });

    test('чужое предложение не сопоставляется', () {
      expect(locatePlaceWord(_text, _place('острова', 2)), isNull);
    });

    test('список несопоставленных мест включает дрейф ё и правку текста', () {
      final places = [
        _place('защищённое', 2),
        _place('двадцатьтридцать', 1),
        _place('высокой', 1),
      ];

      expect(
        unmatchedStressPlaces(_text, places).map((p) => p.word),
        ['защищённое', 'двадцатьтридцать'],
      );
    });
  });
}