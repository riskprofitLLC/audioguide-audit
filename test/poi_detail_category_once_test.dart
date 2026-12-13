// Жалоба владельца: категория на странице POI показывалась дважды —
// бейджем над заголовком И чипом в мета-строке. Остаться должна
// только бейдж (основной визуал), чип категории из мета-строки убран.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

  testWidgets('категория на странице POI — ровно один раз (только бейдж)',
      (tester) async {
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

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: PoiDetailPage(
            poiId: 'poi-01',
            islandId: 'gemiler',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Вход на остров Гемилер'), findsOneWidget);

    // Категория poi-01 — 'entrance' → «Вход»: бейдж в ряду бейджей есть…
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('detail-badges')),
        matching: find.text('Вход'),
      ),
      findsOneWidget,
      reason: 'бейдж категории над заголовком на месте',
    );

    // …а всего на странице текст «Вход» — ровно один: чипа категории
    // в мета-строке больше нет.
    expect(
      find.text('Вход'),
      findsOneWidget,
      reason: 'категория не дублируется чипом в мета-строке',
    );
  });
}
