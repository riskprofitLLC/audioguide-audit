// TASK A1: аудио не живёт в бандле — файлы предложений отдаёт
// audio-store на Frankfurt. Хелпер маппит путь ассета бандла
// (content/<регион>/<локация>/audio/<way>/poi-NN/NNN.mp3) в URL
// audio-store с локалью ru-RU (бандл несёт только русский контент).
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/audio_url.dart';

void main() {
  group('audioStoreUrlForBundlePath', () {
    test('маппит путь бандла в URL audio-store с ru-RU', () {
      expect(
        audioStoreUrlForBundlePath(
          'content/fethiye/gemiler/audio/way/poi-01/001.mp3',
          baseUrl: 'https://example.test/audioguide/audio-store',
        ),
        'https://example.test/audioguide/audio-store/ru-RU/fethiye/gemiler/way/poi-01/001.mp3',
      );
    });

    test('no-way путь тоже маппится', () {
      expect(
        audioStoreUrlForBundlePath(
          'content/kilikia/tashuju-mersin/audio/no-way/poi-20/012.mp3',
          baseUrl: 'https://example.test/audioguide/audio-store',
        ),
        'https://example.test/audioguide/audio-store/ru-RU/kilikia/tashuju-mersin/no-way/poi-20/012.mp3',
      );
    });

    test('не-бандл путь возвращается как есть', () {
      expect(
        audioStoreUrlForBundlePath(
          'https://cdn.example.test/x.mp3',
          baseUrl: 'https://example.test/audioguide/audio-store',
        ),
        'https://cdn.example.test/x.mp3',
      );
    });

    test('пустая база (flutter test) возвращает путь бандла', () {
      expect(
        audioStoreUrlForBundlePath(
          'content/fethiye/gemiler/audio/way/poi-01/001.mp3',
          baseUrl: '',
        ),
        'content/fethiye/gemiler/audio/way/poi-01/001.mp3',
      );
    });
  });

  group('isRemoteAudioPath для URL audio-store', () {
    test('https URL считается удалённым', () {
      expect(
        isRemoteAudioPath(
          'https://example.test/audioguide/audio-store/ru-RU/a/b/c/001.mp3',
        ),
        isTrue,
      );
    });

    test('путь бандла не считается удалённым', () {
      expect(
        isRemoteAudioPath('content/fethiye/gemiler/audio/way/poi-01/001.mp3'),
        isFalse,
      );
    });
  });
}
