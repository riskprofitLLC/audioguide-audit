// Виджет-тесты единого каркаса пустых/ошибочных состояний
// (B8, 9-й проход): StatePlaceholder / ErrorState / NotFoundState.
//
// Проверяем инварианты, на которые опираются экраны: единый
// силуэт (глиф в круге + Ruda-заголовок + приглушённое
// пояснение), отсутствие «голых» Text с ошибкой, тап-цель кнопки
// «Повторить» ≥44 и работу обоих режимов вертикали.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/core/widgets/error_state.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('StatePlaceholder', () {
    testWidgets('рисует глиф, заголовок и пояснение', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const StatePlaceholder(
            icon: LucideIcons.compass,
            title: 'Регионы недоступны',
            description: 'Каталог не загрузился',
          ),
        ),
      );

      expect(find.text('Регионы недоступны'), findsOneWidget);
      expect(find.text('Каталог не загрузился'), findsOneWidget);
      expect(find.byIcon(LucideIcons.compass), findsOneWidget);

      // Заголовок — Ruda h2 из токенов, не «голый» Text.
      final title = tester.widget<Text>(find.text('Регионы недоступны'));

      expect(title.style?.fontFamily, 'Ruda');
      expect(title.style?.fontSize, AppText.h2.fontSize);
    });

    testWidgets('без пояснения не рисует пустой Text', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const StatePlaceholder(
            icon: LucideIcons.map,
            title: 'Пусто',
          ),
        ),
      );

      expect(find.text('Пусто'), findsOneWidget);
      // Ровно два текстовых виджета не появилось: только заголовок.
      expect(find.byType(Text), findsOneWidget);
    });

    testWidgets('compact уменьшает круг и вертикальные отступы', (tester) async {
      Widget box({required bool compact}) {
        return _wrap(
          StatePlaceholder(
            icon: LucideIcons.map,
            title: 'T',
            compact: compact,
          ),
        );
      }

      await tester.pumpWidget(box(compact: false));
      final roomy = tester.getSize(find.byType(Column).first);

      await tester.pumpWidget(box(compact: true));
      final tight = tester.getSize(find.byType(Column).first);

      expect(tight.height, lessThan(roomy.height));
    });

    testWidgets('действия идут столбиком с отступом между ними', (tester) async {
      await tester.pumpWidget(
        _wrap(
          StatePlaceholder(
            icon: LucideIcons.star,
            title: 'Пусто',
            actions: [
              FilledButton(onPressed: () {}, child: const Text('Одно')),
              OutlinedButton(onPressed: () {}, child: const Text('Два')),
            ],
          ),
        ),
      );

      final first = tester.getTopLeft(find.text('Одно'));
      final second = tester.getTopLeft(find.text('Два'));

      // Столбиком, а не в ряд.
      expect(second.dy, greaterThan(first.dy));
    });
  });

  group('ErrorState', () {
    testWidgets('показывает сообщение и кнопку «Повторить»', (tester) async {
      var retries = 0;

      await tester.pumpWidget(
        _wrap(
          ErrorState(onRetry: () => retries += 1),
        ),
      );

      expect(find.text('Не удалось загрузить данные'), findsOneWidget);
      expect(find.text('Повторить'), findsOneWidget);

      // Тап-цель кнопки ≥44 по высоте.
      final button = tester.getSize(find.ancestor(
        of: find.text('Повторить'),
        matching: find.byType(OutlinedButton),
      ));

      expect(button.height, greaterThanOrEqualTo(44));

      await tester.tap(find.text('Повторить'));
      await tester.pump();

      expect(retries, 1);
    });

    testWidgets('без onRetry кнопки нет — состояние только информирует',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const ErrorState(message: 'Сеть недоступна')),
      );

      expect(find.text('Сеть недоступна'), findsOneWidget);
      expect(find.text('Повторить'), findsNothing);
    });

    testWidgets('в клипе не переполняется (прокрутка)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SizedBox(
              height: 120,
              child: ErrorState(onRetry: () {}),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('со свободной высотой колонка без прокрутки', (tester) async {
      // Column с mainAxisSize.min отдаёт детям НЕограниченную высоту —
      // в этом режиме обёртка-прокрутка не нужна.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [ErrorState(onRetry: () {})],
            ),
          ),
        ),
      );

      expect(find.byType(SingleChildScrollView), findsNothing);
    });
  });

  group('NotFoundState', () {
    testWidgets('показывает «Объект не найден» и кнопку «На главную»',
        (tester) async {
      await tester.pumpWidget(_wrap(const NotFoundState()));

      expect(find.text('Объект не найден'), findsOneWidget);
      expect(find.text('На главную'), findsOneWidget);

              // Тап-цель кнопки ≥44.
              final button = tester.getSize(find.ancestor(
                of: find.text('На главную'),
                matching: find.byType(FilledButton),
              ));

              expect(button.height, greaterThanOrEqualTo(44));
            });
          });
}