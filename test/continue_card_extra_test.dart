// Дополнительное покрытие ContinueCard: переход по тапу,
// миниатюра без фото и с битым фото.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:island_guide/features/audio/providers/audio_player_provider.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/home/presentation/widgets/continue_card.dart';
import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/features/settings/services/app_settings.dart';

import 'fakes/fake_audio_gateway.dart';
import 'support/db_titles.dart';
import 'support/test_database.dart';

void main() {
  initTestDatabase();

  Future<ProviderContainer> boot(
    WidgetTester tester, {
    List<Poi>? pois,
  }) async {
    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(gateway: gateway);

    AppSettings().write(
      'recent_items',
      '["poi:gemiler:poi-01"]',
    );

    final container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(service),
        currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        if (pois != null)
          poisFamily('gemiler').overrideWith((ref) async => pois)
        else
          dbLocationContentProvider('gemiler')
              .overrideWith((ref) async => dbTitlesFixture('gemiler')),
      ],
    );

    addTearDown(container.dispose);

    if (pois == null) {
      await tester.runAsync(() async {
        await container.read(poisFamily('gemiler').future);
      });
      rootBundle.clear();
    }

    return container;
  }

  Widget app(ProviderContainer container) {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(
            body: Center(child: ContinueCard()),
          ),
        ),
        GoRoute(
          path: '/poi/:id',
          builder: (_, state) =>
              Scaffold(body: Text('POI ${state.pathParameters['id']}')),
        ),
      ],
    );

    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('тап по карточке открывает страницу точки', (tester) async {
    final container = await boot(tester);

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-continue-card')));
    await tester.pumpAndSettle();

    expect(find.text('POI poi-01'), findsOneWidget);
  });

  testWidgets('точка без фото — глиф-заглушка вместо Image.asset',
      (tester) async {
    final container = await boot(
      tester,
      pois: const [
        Poi(
          id: 'poi-01',
          title: 'Точка без фото',
          latitude: 36.55,
          longitude: 29.06,
          audioPath: 'way/poi-01.mp3',
        ),
      ],
    );

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.mapPin), findsWidgets);
  });

  testWidgets('битое фото — errorBuilder с глифом', (tester) async {
    final container = await boot(
      tester,
      pois: const [
        Poi(
          id: 'poi-01',
          title: 'Точка с битым фото',
          latitude: 36.55,
          longitude: 29.06,
          audioPath: 'way/poi-01.mp3',
          imagePaths: ['no-such-file.jpg'],
        ),
      ],
    );

    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.mapPin), findsWidgets);
  });
}
