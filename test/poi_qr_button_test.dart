// QR-код точки В приложении (36-й проход): кнопка верхней
// выпадающей строки страницы POI открывает шторку-генератор с
// кодом страницы точки (ряд действий над плеером удалён).
//
// Отдельный файл с собственным сидингом gemiler: контент-тест
// грузит poi.json, а такие тесты надёжны только первыми в файле
// (rootBundle.clear, см. AGENTS.md «Testing»).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:island_guide/app/overlay_tracker.dart';
import 'package:island_guide/core/constants/app_constants.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/poi/presentation/pages/poi_detail_page.dart';

import 'support/test_database.dart';

void main() {
  initTestDatabase();

  testWidgets('кнопка «QR-код» открывает шторку с кодом страницы точки',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
      ],
    );

    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container.read(poisFamily('gemiler').future);
    });

    rootBundle.clear();

    // Высокое окно: верхняя строка разворачивается прокруткой,
    // тап не зависит от положения скролла (раскладка строки
    // проверена в poi_detail_top_bar_actions_test на 320 px).
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;

    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: PoiDetailPage(
            poiId: 'poi-06',
            islandId: 'gemiler',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(modalSheetOpenCount.value, 0);

    // Разворачиваем верхнюю строку и тапаем её кнопку QR.
    await tester.drag(
      find.byType(ListView).first,
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('QR-код точки'));

    await tester.pumpAndSettle();

    // Шторка открыта и зарегистрирована в счётчире модальных шторок.
    expect(find.text('QR-код точки'), findsOneWidget);

    expect(modalSheetOpenCount.value, 1);

    // Код построен и ведёт на страницу ЭТОЙ точки — тот же адрес,
    // что умеет открыть сканер QrScanPage.
    expect(find.byType(QrImageView), findsOneWidget);

    expect(
      find.textContaining(
        '${AppConstants.webAppUrl}/#/poi/poi-06?island=gemiler',
      ),
      findsOneWidget,
    );

    // Закрытие крестиком снимает счётчик.
    await tester.tap(find.byTooltip('Закрыть'));

    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsNothing);

    expect(modalSheetOpenCount.value, 0);
  });
}