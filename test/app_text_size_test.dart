// TASK FONT-SCALE-DOWN: замечание владельца «размер шрифта уменьшить
// (на кнопках, текст, заголовки точек, кнопки нижней пилюли)» — откат
// двух увеличений (TASK FONT-SIZE / TASK C) с поправкой на плотный
// Ruda. Правка живёт в токенах AppText; тест фиксирует фактические
// числа: второстепенные тексты откачены к оригиналу, заголовки
// объектов снижены умеренно (не до уровня body), подписи капсулы
// снова мельче.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/core/widgets/detail_title.dart';

void main() {
  // Фактические значения после TASK FONT-SCALE-DOWN.
  const scaledDown = <String, double>{
    'bodyL': 16,
    'body': 14,
    'caption': 12,
    'button': 15,
    'eyebrow': 11,
    'eyebrowMuted': 11,
    'label': 11,
    'badge': 12,
    'meta': 12,
    'sectionTitle': 15,
    // Подзаголовок статьи (markdown ##) — не заголовок объекта:
    // остаётся выше bodyL.
    'h3':  17 ,
    'chip':  13 ,
  };

  // Заголовки объектов снижены умеренно и остаются выше тела текста.
  const objectTitles = <String, double>{
    'display':  32 ,
    'h1':  22 ,
    // Заголовок POI/маршрута на деталях и в шторках карты.
    'h2':  19 ,
    // Заголовок-герой страницы деталей.
    'headline':  27 ,
    // Заголовок карточки поверх фото.
    'cardTitle':  17 ,
  };

  final tokens = <String, TextStyle>{
    'display': AppText.display,
    'h1': AppText.h1,
    'h2': AppText.h2,
    'h3': AppText.h3,
    'bodyL': AppText.bodyL,
    'body': AppText.body,
    'caption': AppText.caption,
    'button': AppText.button,
    'eyebrow': AppText.eyebrow,
    'eyebrowMuted': AppText.eyebrowMuted,
    'badge': AppText.badge,
    'meta': AppText.meta,
    'headline': AppText.headline,
    'sectionTitle': AppText.sectionTitle,
    'chip': AppText.chip,
    'label': AppText.label,
    'cardTitle': AppText.cardTitle,
  };

  test('второстепенные и интерактивные тексты откачены', () {
    for (final entry in scaledDown.entries) {
      expect(tokens[entry.key]!.fontSize, entry.value,
          reason: 'AppText.${entry.key} должен быть ${entry.value} px');
    }
  });

  test('заголовки объектов снижены умеренно', () {
    for (final entry in objectTitles.entries) {
      expect(tokens[entry.key]!.fontSize, entry.value,
          reason: 'AppText.${entry.key} должен быть ${entry.value} px');
    }

    // Умеренность: заголовок объекта не опускается до уровня тела
    // текста и остаётся выше подзаголовка статьи.
    expect(AppText.headline.fontSize! > AppText.bodyL.fontSize!, true);
    expect(AppText.h2.fontSize! > AppText.bodyL.fontSize!, true);
    expect(AppText.cardTitle.fontSize! > AppText.bodyL.fontSize!, true);
    expect(AppText.h2.fontSize! >= AppText.h3.fontSize!, true);
    expect(AppText.display.fontSize! > AppText.h1.fontSize!, true);
    expect(AppText.h1.fontSize! > AppText.h2.fontSize!, true);
    expect(AppText.headline.fontSize! > AppText.h1.fontSize!, true);
    expect(AppText.bodyL.fontSize! > AppText.body.fontSize!, true);
    expect(AppText.body.fontSize! > AppText.caption.fontSize!, true);
    expect(AppText.button.fontSize! >= AppText.chip.fontSize!, true);
  });

  test('тема берёт размеры мелких текстов из токенов AppText', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final text = theme.textTheme;

      expect(text.labelLarge?.fontSize, AppText.label.fontSize);
      expect(text.labelMedium?.fontSize, AppText.label.fontSize);
      expect(text.labelSmall?.fontSize, AppText.label.fontSize);
      expect(text.bodyLarge?.fontSize, AppText.bodyL.fontSize);
      expect(text.bodyMedium?.fontSize, AppText.body.fontSize);
      expect(text.bodySmall?.fontSize, AppText.caption.fontSize);
    }
  });

  testWidgets('подпись кнопки рендерится новым размером без overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 640))
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: Scaffold(
            body: Center(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton(
                    onPressed: () {},
                    child: const Text('Погода'),
                  ),
                  ElevatedButton(
                    onPressed: () {},
                    child: const Text('На карте'),
                  ),
                  OutlinedButton(
                    onPressed: () {},
                    child: const Text('QR-код'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Overflow на 320 px при textScale 1.6 недопустим.
    expect(tester.takeException(), isNull);

    final paragraph = tester.renderObject<RenderParagraph>(
      find.text('Погода'),
    );
    // Подпись кнопки несёт фактический кегль токена, а не только его.
    expect(paragraph.text.style?.fontSize, AppText.button.fontSize);
    expect(paragraph.text.style?.fontSize, 15);
  });

  testWidgets('заголовок деталей POI несёт новый размер', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Center(
            child: DetailTitle('Вход на остров Гемилер'),
          ),
        ),
      ),
    );

    final title = tester.widget<Text>(
      find.text('Вход на остров Гемилер'),
    );
    expect(title.style?.fontSize, AppText.headline.fontSize);
    expect(title.style?.fontSize, 27);
  });
}
