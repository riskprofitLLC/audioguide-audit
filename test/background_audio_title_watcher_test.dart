// N5 (аудит #2): вотчер титула трека — backgroundAudioTrackTitle
// выставляется по локализованному названию точки текущего файла
// и сбрасывается при остановке.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/background_audio_title_watcher.dart';
import 'package:island_guide/features/audio/providers/audio_player_provider.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';
import 'package:island_guide/features/audio/services/background_audio.dart';
import 'package:island_guide/features/poi/models/poi.dart';

import 'fakes/fake_audio_gateway.dart';
import 'support/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  initTestDatabase();

  tearDown(() {
    loadTrackPoisForTest = null;
    backgroundAudioTrackTitle = null;
    trackTitleResolver = null;
  });

  test('титул трека = локализованное название точки; stop → null', () async {
    final gateway = FakeAudioGateway();

    final service = AudioPlayerService(gateway: gateway);

    final container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(service),
      ],
    );

    addTearDown(container.dispose);
    addTearDown(service.dispose);

    // Подмена загрузки POI: «локализованный» (en) титул точки.
    loadTrackPoisForTest = (location) async => [
          const Poi(
            id: 'poi-01',
            title: 'Entrance to Gemiler Island',
            latitude: 36.6,
            longitude: 29.1,
          ),
        ];

    container.read(backgroundAudioTitleWatcherProvider);

    expect(backgroundAudioTrackTitle, isNull);

    // L8: вотчер регистрирует резолвер титула — источники аудио ждут его
    // до создания MediaItem, титул известен на первом эмишене.
    expect(trackTitleResolver, isNotNull);
    expect(
      await trackTitleResolver!('content/fethiye/gemiler/audio/way/poi-01.mp3'),
      'Entrance to Gemiler Island',
    );

    await service.play('content/fethiye/gemiler/audio/way/poi-01.mp3');

    await pumpEventQueue();

    expect(backgroundAudioTrackTitle, 'Entrance to Gemiler Island');

    await service.stop();

    await pumpEventQueue();

    expect(backgroundAudioTrackTitle, isNull);
  });

  test('неизвестный файл — титул не ставится', () async {
    final gateway = FakeAudioGateway();

    final service = AudioPlayerService(gateway: gateway);

    final container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(service),
      ],
    );

    addTearDown(container.dispose);
    addTearDown(service.dispose);

    loadTrackPoisForTest = (location) async => [];

    container.read(backgroundAudioTitleWatcherProvider);

    await service.play('content/fethiye/gemiler/audio/way/poi-99.mp3');

    await pumpEventQueue();

    expect(backgroundAudioTrackTitle, isNull);
  });
}
