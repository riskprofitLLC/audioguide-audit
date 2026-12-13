// Читатель НЕ красит ударные буквы (решение владельца 30.11.2026):
// красные/синие выделения видит только администратор в админке, клиенту
// на проде статья отдаётся обычным текстом. Метки U+0301 для озвучки
// считает конвейер из stress_places отдельно и на рендер не влияют.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/widgets/expandable_text.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';

Widget _wrap(List<MdBlock> blocks) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ExpandableText(blocks: blocks, collapsedLines: 10),
        ),
      ),
    );

void main() {
  testWidgets('статья с маркерами ударений рендерится без окраски',
      (tester) async {
    // Текст с маркерами обоих цветов — как приходит из БД/content-edits.
    final blocks = parseMarkdownBlocks(
      'Бухта Сарсала славится легендой вокзала. '
      'Стены древнего порта стояли именно здесь.',
    );

    await tester.pumpWidget(_wrap(blocks));
    await tester.pumpAndSettle();

    final rich = tester.widget<RichText>(find.byType(RichText).first);
    final spans = <TextSpan>[];

    void collect(InlineSpan span) {
      if (span is TextSpan) {
        if (span.text != null) spans.add(span);
        span.children?.forEach(collect);
      }
    }

    rich.text.visitChildren((span) {
      collect(span as TextSpan);
      return true;
    });

    // Ни один спан статьи не несёт цвета: ударение клиенту не видно.
    for (final span in spans) {
      expect(span.style?.color, isNull,
          reason: 'окраска ударений разрешена только в админке');
    }

    // Сам текст при этом цел — маркеры сняты, ничего не потеряно.
    expect(spans.map((s) => s.text).join(),
        contains('Бухта Сарсала славится легендой вокзала.'));
  });
}