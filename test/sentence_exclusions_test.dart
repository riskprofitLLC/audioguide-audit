// Юнит-тесты вырезания исключённых предложений (tr-TR) из текста статьи.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/utils/sentence_splitter.dart';

void main() {
  const text = 'Первое предложение. Второе предложение! Третье предложение?\n'
      'Четвёртое предложение. Пятое предложение.';

  test('пустое множество исключений возвращает текст как есть', () {
    expect(removeExcludedSentences(text, const {}), text);
  });

  test('исключение одного предложения вырезает его целиком', () {
    final out = removeExcludedSentences(text, {2});
    expect(out, isNot(contains('Второе предложение!')));
    expect(out, contains('Первое предложение.'));
    expect(out, contains('Третье предложение?'));
  });

  test('исключение нескольких предложений в разных абзацах', () {
    final out = removeExcludedSentences(text, {1, 4});
    expect(out, isNot(contains('Первое предложение.')));
    expect(out, isNot(contains('Четвёртое предложение.')));
    expect(out, contains('Второе предложение!'));
    expect(out, contains('Пятое предложение.'));
  });

  test('исключение всех предложений даёт пустой текст', () {
    final out = removeExcludedSentences(text, {1, 2, 3, 4, 5});
    expect(out.trim(), isEmpty);
  });

  test('номера вне диапазона игнорируются', () {
    final out = removeExcludedSentences(text, {99});
    expect(out, text);
  });

  test('заголовки и квиз не нумеруются и не вырезаются', () {
    const withQuiz = '# Заголовок\n\nПервое предложение. Второе предложение.\n\n'
        ':::quiz\nВопрос?\n+ верно\n- неверно\n:::\n';
    final out = removeExcludedSentences(withQuiz, {1});
    expect(out, contains('# Заголовок'));
    expect(out, contains(':::quiz'));
    expect(out, isNot(contains('Первое предложение.')));
    expect(out, contains('Второе предложение.'));
  });

  test('двойные пробелы после вырезания схлопываются', () {
    final out = removeExcludedSentences('Альфа бета. Гамма дельта. Эпсилон.', {2});
    expect(out, isNot(contains('  ')));
    expect(out, contains('Альфа бета.'));
    expect(out, contains('Эпсилон.'));
  });
}
