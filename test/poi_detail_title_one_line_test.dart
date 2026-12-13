// Жалоба владельца: длинный заголовок («Вход на остров Гемилер»)
// переносился на вторую строку. Заголовок деталей обязан помещаться
// в ОДНУ строку за счёт уменьшения шрифта (DetailTitle/FittedBox),
// без ellipsis, при 320 px и textScale 1.0/1.6.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/design_tokens.dart';
import 'package:island_guide/core/widgets/detail_title.dart';
import 'package:island_guide/features/audio/providers/audio_player_provider.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/poi/presentation/pages/poi_detail_page.dart';

import 'fakes/fake_audio_gateway.dart';
import 'support/test_database.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'support/db_titles.dart';

void main() {
  initTestDatabase();

  testWidgets('длинный заголовок POI — одна строка на 320px при ts1.0 и ts1.6',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Semantics-дерево в widget-тесте по умолчанию не строится.
    final semantics = tester.ensureSemantics();

    final container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(
          AudioPlayerService(gateway: FakeAudioGateway()),
        ),
        // Названия точек живут только в БД: фикстура вместо bundлового title.
        dbLocationContentProvider('gemiler')
            .overrideWith((ref) async => dbTitlesFixture('gemiler')),
      ],
    );

    addTearDown(container.dispose);

    // poi.json Гемилера (~55 КБ) не грузится под FakeAsync — сеем в
    // runAsync и читаем из кеша провайдеров (паттерн tree_navigation_test).
    await tester.runAsync(() async {
      await container.read(poisFamily('gemiler').future);
    });

    rootBundle.clear();

    Future<void> pumpAt(double textScale) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 800),
              textScaler: TextScaler.linear(textScale),
            ),
            child: const MaterialApp(
              home: PoiDetailPage(
                poiId: 'poi-01',
                islandId: 'gemiler',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final ts in [1.0, 1.6]) {
      await pumpAt(ts);

      // Полный текст на месте, без обрезания ellipsis.
      final titleText = tester.widget<Text>(
        find.text('Вход на остров Гемилер'),
      );
      expect(titleText.data, 'Вход на остров Гемилер');
      expect(titleText.overflow, isNot(TextOverflow.ellipsis));
      expect(
        find.bySemanticsLabel(RegExp('Вход на остров Гемилер')),
        findsWidgets,
        reason: 'semantics-label заголовка сохранён (ts$ts)',
      );

      // FittedBox(scaleDown) кладёт ребёнка без ограничения ширины и
      // сжимает под доступную: высота заголовка — не больше одной
      // строки (34 px * 1.16 * textScale). При переносе было бы ~2×.
      final box = tester.renderObject<RenderBox>(find.byType(DetailTitle));
      final singleLine = AppText.headline.fontSize! * 1.16 * ts;

      expect(
        box.size.height,
        lessThanOrEqualTo(singleLine + 0.5),
        reason: 'заголовок в одну строку на 320px, ts$ts '
            '(высота ${box.size.height}, одна строка $singleLine)',
      );
    }

    semantics.dispose();
  });
}
