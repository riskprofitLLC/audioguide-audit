// AUDIT3-REST (находка audit3-code №11): `showAppSnackBar` — единственный
// разрешённый путь показа SnackBar (6-й проход). Покрыты инварианты,
// которые ломались в прошлых проходах: плашка над капсулой навигации,
// таймал работает даже с действием, и любая комбинация из двух действий
// не роняет null-check (N-F16).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/navigation/navigation_shell.dart';
import 'package:island_guide/app/overlay_tracker.dart';
import 'package:island_guide/core/widgets/app_snack_bar.dart';

void main() {
  testWidgets('одно действие: кнопка в слоте action, таймаут работает',
      (tester) async {
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppSnackBar(
                context,
                'Трек удалён',
                actionLabel: 'Отменить',
                onAction: () => taps++,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(find.text('Трек удалён'), findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Отменить'), findsOneWidget);

    // Действие зовёт колбэк.
    await tester.tap(find.widgetWithText(SnackBarAction, 'Отменить'));
    expect(taps, 1);

    // Плашка уходит по таймеру, а не висит вечно (persist = false).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Трек удалён'), findsNothing);
  });

  testWidgets('два действия едут рядом под текстом и оба работают',
      (tester) async {
    var first = 0;
    var second = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppSnackBar(
                context,
                'Подборка удалена',
                actionLabel: 'Восстановить',
                onAction: () => first++,
                secondaryActionLabel: 'Скрыть',
                secondaryOnAction: () => second++,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    // Оба действия на экране; слота action нет — они в Column под текстом.
    expect(find.widgetWithText(SnackBarAction, 'Восстановить'), findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Скрыть'), findsOneWidget);

    await tester.tap(find.widgetWithText(SnackBarAction, 'Восстановить'));
    await tester.pump();
    await tester.tap(find.widgetWithText(SnackBarAction, 'Скрыть'));

    expect(first, 1);
    expect(second, 1);
  });

  testWidgets('второе действие без первого не роняет плашку', (tester) async {
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppSnackBar(
                context,
                'Сохранено',
                secondaryActionLabel: 'Открыть',
                secondaryOnAction: () => taps++,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(find.text('Сохранено'), findsOneWidget);

    await tester.tap(find.widgetWithText(SnackBarAction, 'Открыть'));
    expect(taps, 1);
  });

  /// Возвращает (фактический отступ плашки, ожидаемый по
  /// NavigationShell.sheetBottomInset + подъём под мини-плеер).
  Future<(double, double)> snackBottomInset(
    WidgetTester tester, {
    required bool withMiniPlayer,
  }) async {
    addTearDown(() {
      miniPlayerVisible.value = false;
      modalSheetOpenCount.value = 0;
    });

    late BuildContext context;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) {
              context = ctx;

              return TextButton(
                onPressed: () => showAppSnackBar(context, 'Готово'),
                child: const Text('go'),
              );
            },
          ),
        ),
      ),
    );

    // Флаг видимости мини-плеера выставляем ПОСЛЕ сборки дерева и до
    // показа плашки — именно в этом состоянии её зовёт приложение.
    miniPlayerVisible.value = withMiniPlayer;

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    final margin =
        tester.widget<SnackBar>(find.byType(SnackBar)).margin as EdgeInsets;

    final expected = NavigationShell.sheetBottomInset(context) +
        (withMiniPlayer ? 66.0 : 0.0);

    return (margin.bottom, expected);
  }

  testWidgets('без мини-плеера отступ равен инсету шторки', (tester) async {
    final (actual, expected) = await snackBottomInset(tester, withMiniPlayer: false);
    expect(actual, expected);
  });

  testWidgets('с мини-плеером плашка поднята на высоту пилюли', (tester) async {
    final (actual, expected) = await snackBottomInset(tester, withMiniPlayer: true);
    expect(actual, expected);
  });
}
