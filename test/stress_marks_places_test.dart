// Метки ударений по адресу «слово + номер предложения»: синтетическая
// статья (не копия контента БД) с известными предложениями и словами.
//
// Покраски здесь нет намеренно (решение владельца 30.11.2026): клиенту
// ударения не видны, модуль отвечает только за метку U+0301 для озвучки.

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';
import 'package:island_guide/features/content/services/stress_marks.dart';

/// Статья без маркеров ударений — как её отдаёт читателю разбор блоков.
String _cleanArticle() =>
    parseMarkdownBlocks(_article).map(blockPlainText).join('\n');

const _article = r'''
Остров Туманный лежит в северной части залива. Он невелик, но хранит много тайн.

На берегу стоит старая крепость. Её стены помнят штормы и сражения. Внутри крепости сохранилась часовня.

Тропа ведёт от причала к вершине. По пути встречаются руины домов и старый колодец. Вода в колодце всегда холодная.

:::quiz
Что стоит на берегу острова?
- Маяк
- Крепость
+ Часовня
> На берегу стоит старая крепость.
:::
''';

void main() {
  test('места ударений дают метки по адресу (синтетическая статья)', () {
    final marked = applyStress(_cleanArticle(), const [
      StressMark(poi: 'poi-01', word: 'Туманный', sentence: 1, color: StressMarkColor.red, letter: 'у'),
      StressMark(poi: 'poi-01', word: 'залива', sentence: 1, color: StressMarkColor.red, letter: 'и'),
      StressMark(poi: 'poi-01', word: 'невелик', sentence: 2, color: StressMarkColor.red, letter: 'и'),
      StressMark(poi: 'poi-01', word: 'крепость', sentence: 3, color: StressMarkColor.red, letter: 'е'),
      StressMark(poi: 'poi-01', word: 'стены', sentence: 4, color: StressMarkColor.red, letter: 'е'),
      StressMark(poi: 'poi-01', word: 'часовня', sentence: 5, color: StressMarkColor.red, letter: 'о'),
      StressMark(poi: 'poi-01', word: 'причала', sentence: 6, color: StressMarkColor.red, letter: 'а'),
      StressMark(poi: 'poi-01', word: 'колодец', sentence: 7, color: StressMarkColor.red, letter: 'о'),
      StressMark(poi: 'poi-01', word: 'холодная', sentence: 8, color: StressMarkColor.red, letter: 'о'),
    ]);

    // Мультимножество букв с меткой U+0301 — порядок внутри предложения
    // не важен.
    final stressed = <String>[];
    for (var i = 0; i < marked.length - 1; i++) {
      if (marked.codeUnitAt(i + 1) == combiningAcute.codeUnitAt(0)) {
        stressed.add(marked[i]);
      }
    }

    final expected = ['у', 'и', 'и', 'е', 'е', 'о', 'а', 'о', 'о']..sort();
    expect([...stressed]..sort(), expected);
  });
}
