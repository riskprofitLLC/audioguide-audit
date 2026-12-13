import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/design_tokens.dart';
import 'package:island_guide/features/content/services/markdown_blocks.dart';

/// Ветки рендера markdown-блоков, которых нет в markdown_blocks_test:
/// plainText у MdText/MdHeading, квиз вне статьи, пустой TextSpan,
/// жирный/ccылка в _spansToTextSpans, перестройка спанов без буквицы.
void main() {
  group('plainText спанов', () {
    test('MdText/MdBold/MdLink отдают свой текст', () {
      expect(const MdText('а').plainText, 'а');
      expect(const MdBold('б').plainText, 'б');
      expect(const MdLink('г', 'https://x').plainText, 'г');
    });
  });

  group('blockPlainText', () {
    test('заголовок — его текст', () {
      expect(blockPlainText(const MdHeading('Заголовок')), 'Заголовок');
    });

    test('квиз не входит в текст статьи', () {
      final blocks = parseMarkdownBlocks(':::quiz\nВопрос?\n+ да\n- нет\n> пояснение\n:::');
      expect(blocks.single, isA<MdQuiz>());
      expect(blockPlainText(blocks.single), isEmpty);
    });

    test('абзац с мягким переносом склеивается пробелом', () {
      final blocks = parseMarkdownBlocks('первая строка\nвторая строка');
      expect(blockPlainText(blocks.single), 'первая строка вторая строка');
    });
  });

  group('mdBlockTextSpan', () {
    test('квиз рендерится пустым спаном', () {
      final blocks = parseMarkdownBlocks(':::quiz\nВ?\n+ да\n:::');
      final span = mdBlockTextSpan(blocks.single);
      expect(span.text, '');
      expect(span.children, isNull);
    });

    test('абзац с жирным и ссылкой: жирный w700, ссылка — нейтральный текст', () {
      final blocks = parseMarkdownBlocks('текст **жирный** и [ссылка](https://x) конец');
      final span = mdBlockTextSpan(blocks.single, style: AppText.body);
      final children = span.children!;
      final bold = children.cast<TextSpan>().firstWhere((c) => c.text == 'жирный');
      expect((bold.style!.fontWeight), FontWeight.w700);
      final link = children.cast<TextSpan>().firstWhere((c) => c.text == 'ссылка');
      // D5: ссылка рендерится как обычный текст — без собственного стиля
      expect(link.style, isNull);
    });
  });
}
