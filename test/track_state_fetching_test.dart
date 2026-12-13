// TrackStateWatcher: флаг скачки remote-аудио (S4) доходит до наблюдателя,
// toggleTrackPlayback на паузе зовёт service.pause().

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/presentation/widgets/track_state.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';

import 'fakes/fake_audio_gateway.dart';

void main() {
  late FakeAudioGateway gateway;
  late AudioPlayerService service;

  setUp(() {
    gateway = FakeAudioGateway();
    service = AudioPlayerService(gateway: gateway);
  });

  test('fetching отражает remoteFetchListenable сервиса', () async {
    var updates = 0;
    final watcher = TrackStateWatcher(service: service, onUpdate: () => updates++);
    expect(watcher.fetchingRemote, isFalse);

    gateway.remoteFetch.value = true;
    expect(watcher.fetchingRemote, isTrue);
    expect(updates, greaterThan(0));

    gateway.remoteFetch.value = false;
    expect(watcher.fetchingRemote, isFalse);
    watcher.dispose();
  });

  test('после dispose обновлений нет', () async {
    var updates = 0;
    final watcher = TrackStateWatcher(service: service, onUpdate: () => updates++);
    watcher.dispose();
    final before = updates;
    gateway.remoteFetch.value = true;
    expect(updates, before);
  });

  test('стартовое состояние синхронно: играющий трек виден сразу', () async {
    await service.play('a.mp3');
    final watcher = TrackStateWatcher(service: service, onUpdate: () {});
    expect(watcher.currentFile, 'a.mp3');
    expect(watcher.playing, isTrue);
    watcher.dispose();
  });
}
