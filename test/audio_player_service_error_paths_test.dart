// Тесты путей ошибок сервиса плеера: откат после неудачной загрузки
// очереди предложений, seek в середину очереди, volumeListenable.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/audio_player_service.dart';

import 'fakes/fake_audio_gateway.dart';

void main() {
  late FakeAudioGateway gateway;
  late AudioPlayerService service;

  setUp(() {
    gateway = FakeAudioGateway();
    service = AudioPlayerService(gateway: gateway);
  });

  group('playSentences — ошибка загрузки', () {
    test('setAsset падает → currentFile откатывается к прежнему файлу', () async {
      await service.play('old.mp3');
      expect(service.currentFile, 'old.mp3');

      gateway.failSetAssetOnce = true;
      await service.playSentences(['a.mp3', 'b.mp3'], 'track.mp3');

      // состояние восстановлено на прежний трек
      expect(service.currentFile, 'old.mp3');
      expect(gateway.loaded, contains('old.mp3'));
      // неудачный ассет дважды не грузился
      expect(gateway.loaded.where((f) => f == 'a.mp3'), isEmpty);
    });

    test('setAsset падает при пустом previous → currentFile null', () async {
      gateway.failSetAssetOnce = true;
      await service.playSentences(['a.mp3'], 'track.mp3');
      expect(service.currentFile, isNull);
    });

    test('пустой список предложений — ранний выход', () async {
      await service.playSentences(const [], 'track.mp3');
      expect(service.currentFile, isNull);
      expect(gateway.playCalls, 0);
    });
  });

  group('prepareSentences — ошибка загрузки', () {
    test('setAsset падает → откат к прежнему файлу, исключения наружу нет', () async {
      await service.play('old.mp3');
      gateway.failSetAssetOnce = true;
      await service.prepareSentences(['a.mp3', 'b.mp3'], 'track.mp3');
      expect(service.currentFile, 'old.mp3');
    });
  });

  group('seek в очередь предложений', () {
    test('seekAndPlay во второе предложение грузит его и ищет внутри', () async {
      await service.playSentences(
        ['s1.mp3', 's2.mp3', 's3.mp3'],
        'track.mp3',
        totalDuration: const Duration(seconds: 30),
        sentenceDurations: [
          const Duration(seconds: 10),
          const Duration(seconds: 10),
          const Duration(seconds: 10),
        ],
      );
      gateway.loaded.clear();

      // 15-я секунда трека — второе предложение, 5-я секунда внутри него
      await service.seekAndPlay(const Duration(seconds: 15));

      expect(gateway.loaded, ['s2.mp3']);
      expect(service.currentFile, 'track.mp3');
      expect(service.isPlaying, isTrue);
    });
  });

  group('volume', () {
    test('volumeListenable отдаёт текущую громкость и обновляется', () async {
      expect(service.volumeListenable.value, 1.0);
      await service.setVolume(0.5);
      expect(service.volumeListenable.value, 0.5);
      // кламп за границы
      await service.setVolume(5);
      expect(service.volume, 1.0);
      await service.setVolume(-1);
      expect(service.volume, 0.0);
    });
  });

  group('состояние плеера после ошибки', () {
    test('после отката прежний трек можно остановить штатно', () async {
      await service.play('old.mp3');
      gateway.failSetAssetOnce = true;
      await service.playSentences(['a.mp3'], 'track.mp3');
      await service.stop();
      expect(service.currentFile, isNull);
      expect(service.isPlaying, isFalse);
      expect(gateway.stopCalls, greaterThanOrEqualTo(1));
    });
  });
}
