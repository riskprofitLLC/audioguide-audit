// Панель выделенных слов админки: ДВЕ СТРОКИ (решение владельца
// 16.11.2026) — верхняя для слов с КРАСНОЙ ударной буквой, нижняя для
// слов с СИНЕЙ. Живой список строится из диапазонов rich-модели, перед
// каждым словом — номер предложения (= имя файла озвучки 012.mp3).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/admin/presentation/widgets/highlighted_words_panel.dart';
import 'package:island_guide/features/admin/services/rich_text_model.dart';
import 'package:island_guide/features/admin/services/sentence_numbering.dart';

void main() {
  testWidgets('две строки: красные сверху, синие снизу', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HighlightedWordsPanel(
            redWords: [
              HighlightedWordRef(word: 'базилики', sentence: 12),
              HighlightedWordRef(word: 'подъём', sentence: 40),
            ],
            blueWords: [
              HighlightedWordRef(
                  word: 'тесным', sentence: 7, color: StressColor.blue),
            ],
          ),
        ),
      ),
    );

    // Заголовки обеих строк со счётчиком.
    expect(find.text('КРАСНЫЕ · 2'), findsOneWidget);
    expect(find.text('СИНИЕ · 1'), findsOneWidget);

    // Слова и номера предложений (три знака, как у mp3).
    expect(find.text('базилики'), findsOneWidget);
    expect(find.text('подъём'), findsOneWidget);
    expect(find.text('тесным'), findsOneWidget);
    expect(find.text('012'), findsOneWidget);
    expect(find.text('040'), findsOneWidget);
    expect(find.text('007'), findsOneWidget);

    // Ключи чипов разделены по цвету.
    expect(find.byKey(const ValueKey('highlighted-word-red-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('highlighted-word-red-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('highlighted-word-blue-0')), findsOneWidget);

    // Красная строка ВЫШЕ синей.
    final redRect = tester.getRect(find.text('КРАСНЫЕ · 2'));
    final blueRect = tester.getRect(find.text('СИНИЕ · 1'));
    expect(redRect.top, lessThan(blueRect.top));
  });

  testWidgets(
      'длинное «слово» из сломанного маркера не вылезает за экран',
      (tester) async {
    // Маркер ==…== может захватить целую фразу — чип обязан
    // резаться ellipsis, а не рвать раскладку (поймано браузером:
    // RenderFlex overflowed by 53 pixels).
    final long = 'а' * 200;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: HighlightedWordsPanel(
                redWords: [
                  HighlightedWordRef(word: long, sentence: 1),
                ],
                blueWords: const [],
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);

    final chip =
        tester.getRect(find.byKey(const ValueKey('highlighted-word-red-0')));

    expect(chip.width, lessThanOrEqualTo(320));
  });

  testWidgets('пустой список — подсказка вместо чипов', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body:
              HighlightedWordsPanel(redWords: [], blueWords: []),
        ),
      ),
    );

    expect(find.text('КРАСНЫЕ'), findsNothing);

    expect(find.textContaining('Выдели слово'), findsOneWidget);
  });

  testWidgets('только синие слова — красная строка не рисуется',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HighlightedWordsPanel(
            redWords: [],
            blueWords: [
              HighlightedWordRef(
                  word: 'тесным', sentence: 7, color: StressColor.blue),
            ],
          ),
        ),
      ),
    );

    expect(find.text('КРАСНЫЕ · 0'), findsNothing);
    expect(find.textContaining('Выдели слово'), findsNothing);
    expect(find.text('СИНИЕ · 1'), findsOneWidget);
  });
}