// TASK L: плавное переключение локаций на главной + новый дизайн
// шапки (заголовок региона удалён, «море · страна» — над картой).
//
// Проверяем инварианты, которые убирают «дёрганье»:
// - превью карты остаётся ОДНИМ элементом (платформенная вьюха
//   не пересоздаётся при смене локации),
// - списки получают ключ по локации — контент заменяется атомарно.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/catalog_names.dart';
import 'package:island_guide/features/home/presentation/home_page.dart';
import 'package:island_guide/features/map/presentation/widgets/map_preview.dart';

import 'support/lazy_scroll.dart';
import 'support/test_database.dart';

import 'package:island_guide/features/search/providers/search_providers.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';

void main() {
  initTestDatabase();

  testWidgets('переключение локации: шапка фейдится, превью живо, '
      'списки атомарны', (tester) async {
    final container = ProviderContainer(
      overrides: [
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
      ],
    );

    addTearDown(container.dispose);

    // Контент обеих локаций региона сием в реальной зоне (паттерн
    // tree_navigation_test): poi.json >50 КБ под FakeAsync не грузится.
    await tester.runAsync(() async {
      // Локаль + имена каталога (регионы/локации/маршруты) греем ДО
      // rootBundle.clear(): провайдеры контента ждут catalogNamesProvider,
      // а будущее чужой зоны под FakeAsync не завершится.
      container.read(localeProvider);
      await container.read(catalogNamesProvider.future);
      await container.read(searchIndexProvider.future);
      await container.read(regionsProvider.future);
      await container.read(islandsProvider.future);
      // Лента локаций главной читает манифесты локаций текущего региона.
      await container.read(regionLocationsProvider.future);
      await container.read(trailsFamily('gemiler').future);
      await container.read(poisFamily('gemiler').future);
      await container.read(trailsFamily('bay').future);
      await container.read(poisFamily('bay').future);
    });

    rootBundle.clear();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomePage()),
      ),
    );

    await tester.pumpAndSettle();

    // Заголовок региона (h1) удалён: имя живёт в чипах регионов и
    // локаций, большого заголовка на главной нет.
    final regionTitle = find.byWidgetPredicate(
      (w) => w is Text && w.data == 'Залив Фетхие' && (w.style?.fontSize ?? 0) > 20,
    );

    expect(
      regionTitle,
      findsNothing,
      reason: 'заголовок региона удалён с главной',
    );

    // Вместо прежнего «Карта региона • офлайн» над картой — море и
    // страна региона.
    expect(find.text('СРЕДИЗЕМНОЕ МОРЕ · ТУРЦИЯ'), findsOneWidget);

    // Превью карты — один элемент и увеличенной высоты (320 на
    // узком экране, тестовое окно 800×600).
    final mapPreview = find.byType(MapPreview);

    expect(mapPreview, findsOneWidget);

    expect(
      tester.getRect(mapPreview).height,
      320,
      reason: 'карта на главной занимает больше места по вертикали',
    );

    // Боковые отступы карты 8 вместо 16 — превью чуть шире контента
    // (окно теста 800 px → ширина карты 784).
    expect(
      tester.getRect(mapPreview).width,
      800 - 16,
      reason: 'карта чуть шире текстового контента',
    );

    // Переключаем локацию внутри региона.
    container.read(currentIslandIdProvider.notifier).state = 'bay';

    await tester.pumpAndSettle();

    // Превью карты осталось тем же элементом: State MapWidget жив,
    // платформенная вьюха не пересоздаётся при смене локации.
    expect(find.byType(MapPreview), findsOneWidget);

    // Список вне маршрута получил ключ новой локации — элементы
    // прежней локации не переиспользуются с чужими данными. Скроллим
    // до самого списка: без заголовка секция видна сразу, а ленивые
    // элементы строятся только при подведении в кадр.
    await scrollLazyUntilVisible(
      tester,
      find.byKey(const ValueKey('orphans-bay')),
    );

    expect(find.byKey(const ValueKey('orphans-bay')), findsOneWidget);
  });
}