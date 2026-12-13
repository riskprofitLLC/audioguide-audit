// Липкая панель аудио — тоже поверхность БОЛЬШОГО плеера трека:
// пока она на экране, мини-плеер молчит (TASK MINI-PLAYER-DUP,
// рецидив 03.12.2026).
//
// Жалоба владельца: «маленький плеер появляется при свайпе … после
// возврата обратно на страницу большого плеера должен пропадать».
// Панель появляется, когда плеер статьи ушёл за верх экрана; если
// сам AudioGuidePlayer при этом уже снят из дерева (дальняя
// прокрутка), реестр остался бы пустым и пилюля соседствовала бы с
// панелью. Поэтому панель занимает трек в реестре на время жизни
// виджета.
//
// Отдельный файл: один контент-тест на файл (rootBundle под FakeAsync,
// см. AGENTS.md).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/overlay_tracker.dart';
import 'package:island_guide/features/audio/providers/audio_player_provider.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/poi/presentation/pages/poi_detail_page.dart';

import 'fakes/fake_audio_gateway.dart';
import 'support/test_database.dart';

final _track = 'content/fethiye/gemiler/audio/no-way/poi-11.mp3';

/// Длинная статья из БД: страница точки становится прокручиваемой и
/// плеер статьи уходит за верхний край экрана (TASK G — текстовых
/// файлов в бандле нет, статья приходит из БД).
DbLocationContent longArticleDb() {
  final paragraph = 'Длинный абзац статьи про остров и его достопримечательности. '
      'В нём достаточно символов, чтобы страница точки прокручивалась '
      'и плеер статьи уходил за верхний край экрана.';

  return DbLocationContent(
    island: 'gemiler',
    lang: 'ru-RU',
    sentences: const [],
    texts: {
      'poi-11': DbPoiText(
        title: 'Заголовок из БД',
        article: List.filled(40, paragraph).join('\n\n'),
      ),
    },
    stress: const [],
  );
}

void main() {
  initTestDatabase();

  setUp(resetFullAudioSurfacesForTests);

  testWidgets('липкая панель занимает трек в реестре больших плееров',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = AudioPlayerService(gateway: FakeAudioGateway());

    final container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(service),
        activePackLocaleProvider.overrideWith((ref) => null),
        dbLocationContentProvider('gemiler')
            .overrideWith((ref) async => longArticleDb()),
      ],
    );

    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container.read(poisFamily('gemiler').future);
    });

    rootBundle.clear();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.6),
              ),
              child: const PoiDetailPage(
                  poiId: 'poi-11', islandId: 'gemiler'),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    await service.play(_track);

    await tester.pumpAndSettle();

    // Прокрутка уводит плеер статьи за верх — липкая панель на экране.
    var appeared = false;

    for (var i = 0; i < 14 && !appeared; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));

      await tester.pumpAndSettle();

      appeared = find
          .byKey(const ValueKey('poi-sticky-audio'))
          .evaluate()
          .isNotEmpty;
    }

    expect(appeared, isTrue,
        reason: 'предусловие: плеер ушёл за верх, панель управляет треком');

    expect(fullAudioSurfaceShows(_track), isTrue,
        reason:
            'рецидив TASK MINI-PLAYER-DUP: панель — тоже большой плеер '
            'трека, два плеера одновременно запрещены');

    // Уход со страницы снимает регистрацию.
    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pumpAndSettle();

    expect(fullAudioSurfaceShows(_track), isFalse,
        reason: 'уход виджета обязан освободить реестр');
  });
}