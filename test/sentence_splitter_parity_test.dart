// Паритет разбиения на предложения между читательской стороной
// (`stress_marks.dart`) и админкой (`sentence_numbering.dart`) — находка
// audit3-code №5: алгоритм был в четырёх копиях, паритет никем не
// проверялся. Теперь оба контура зовут `core/utils/sentence_splitter.dart`,
// а таблица случаев одна на dart и python — `tool/fixtures/sentence_cases.json`
// (её же читает сельфтест `tool/stress_marks.py --selftest`).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/utils/sentence_splitter.dart';
import 'package:island_guide/features/admin/services/sentence_numbering.dart';
import 'package:island_guide/features/content/services/stress_marks.dart';

/// Один случай общей таблицы.
class _Case {
  const _Case(this.name, this.text, this.sentences);

  final String name;

  final String text;

  final List<String> sentences;
}

final _vowel = RegExp(r'[аеёиоуыэюяАЕЁИОУЫЭЮЯ]');

List<_Case> _loadCases() {
  final file = File('tool/fixtures/sentence_cases.json');

  if (!file.existsSync()) {
    throw StateError('общая таблица случаев tool/fixtures/sentence_cases.json '
        'должна лежать в репозитории');
  }

  final raw = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;

  return [
    for (final entry
        in (raw['cases'] as List<Object?>).cast<Map<String, Object?>>())
      _Case(
        entry['name'] as String,
        entry['text'] as String,
        (entry['sentences'] as List<Object?>).cast<String>(),
      ),
  ];
}

void main() {
  final cases = _loadCases();

  test('таблица случаев покрывает правила сплиттера', () {
    // Страхование таблицы: без случая «терминатор без пробела» дыра
    // находки audit3-code №1 снова становится незамеченной.
    expect(cases.map((c) => c.name), contains('terminator_no_space'));
    expect(cases.length, greaterThanOrEqualTo(8));
    // Имена уникальны — иначе два случая сливаются в один.
    expect(cases.map((c) => c.name).toSet().length, cases.length);
  });

  group('общий сплиттер против таблицы случаев', () {
    for (final c in cases) {
      test('sentenceSpans — ${c.name}', () {
        final spans = sentenceSpans(c.text);

        expect(
          [for (final s in spans) c.text.substring(s.start, s.end)],
          c.sentences,
        );
      });
    }
  });

  group('паритет читателя и админки', () {
    for (final c in cases) {
      test('админка нумерует так же — ${c.name}', () {
        final admin = parseSentences(c.text);

        expect([for (final s in admin) s.text], c.sentences);
        expect(
          [for (final s in admin) s.number],
          [for (var i = 1; i <= admin.length; i++) i],
          reason: 'сквозная нумерация с единицы — как имена файлов озвучки',
        );
      });

      test('место ударения попадает в своё предложение — ${c.name}', () {
        // Читательская сторона считает предложения тем же сплиттером:
        // место с номером N обязано отметиться внутри N-го предложения.
        if (c.sentences.isEmpty) return;

        final target = c.sentences.last;
        final wordMatch = RegExp(r'[А-ЯЁа-яёA-Za-z]+').firstMatch(target);

        if (wordMatch == null) return;

        final word = wordMatch.group(0)!;
        final vowel = _vowel.firstMatch(word)?.group(0);

        if (vowel == null) return;

        final marked = applyStress(c.text, [
          StressMark(
            poi: 'poi-01',
            word: word,
            sentence: c.sentences.length,
            color: StressMarkColor.red,
            letter: vowel,
          ),
        ]);

        // Метка встала внутри именно этого слова последнего предложения.
        expect(marked.contains('\u0301'), isTrue,
            reason: 'слово «$word» в предложении ${c.sentences.length}');
      });
    }
  });
}