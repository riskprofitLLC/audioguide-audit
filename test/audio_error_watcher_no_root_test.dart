// COV-MISC: ошибка плеера без root-навигатора (приложение ещё не
// поднялось / уже разобрано) — снекбар не показывается, но и краша
// нет: повторная попытка откладывается на следующий кадр.
// Отдельный файл: здесь IslandGuideApp НЕ поднимается, поэтому
// AppRouter.rootNavigatorContext == null.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/router.dart';
import 'package:island_guide/features/audio/providers/audio_error_watcher.dart';
import 'package:island_guide/features/audio/providers/audio_player_provider.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';

import 'fakes/fake_audio_gateway.dart';

void main() {
  testWidgets('без root-контекста ошибка не роняет приложение',
      (tester) async {
    expect(AppRouter.rootNavigatorContext, isNull);

    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(gateway: gateway);

    final container = ProviderContainer(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);

    // Подписываемся на ошибки плеера без единого виджета приложения;
    // считаем события потока — ошибка обязана дойти до слушателя.
    var errorEvents = 0;
    final sub = container.listen(audioErrorWatcherProvider, (_, next) {
      next.whenData((_) => errorEvents++);
    });
    addTearDown(sub.close);

    await service.playSentences(['a.mp3', 'b.mp3'], 'track.mp3');
    gateway.failSetAssetOnce = true;
    gateway.emitCompleted();

    // Даём отработать postFrameCallback из showError.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(errorEvents, 1,
        reason: 'ошибка плеера дошла до слушателя, даже без root-контекста');
  });
}
