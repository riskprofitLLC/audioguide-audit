// S8-регрессия: перемотка трека (seek/seekAndPlay) обязана работать и
// для remote-файлов языкового пакета — длительности очереди берутся
// не из rootBundle (там URL не лежит), а через инъекцию/кеш, и позиция
// трека маппится в нужное предложение.
//
// B1-проверка на уровне сервиса: относительные URL пака уходят в
// гейтвей как есть (резолв в абсолютный URL — внутри JustAudioGateway),
// а seek раскладывает позицию по очереди корректно.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/audio_player_service.dart';
import 'package:island_guide/features/audio/services/audio_url.dart';

import 'fakes/fake_audio_gateway.dart';

/// URL предложений из живого en-US пака (root-относительные).
const List<String> _packSentences = <String>[
  '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3',
  '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/002.mp3',
  '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/003.mp3',
];

/// Логический путь трека — как Poi.audioAssetPath (идентификатор).
const String _logical = 'content/fethiye/gemiler/audio/way/poi-01.mp3';

/// Длительности предложений по 3 с — как считал бы audioDurationOf
/// из байтов mp3.
Future<Duration?> _fakeDurationOf(String path) async {
  if (_packSentences.contains(path)) {
    return const Duration(seconds: 3);
  }
  return null;
}

void main() {
  test('B1: относительный URL пака резолвится в remote-источник', () {
    for (final url in _packSentences) {
      final resolved = resolveAudioUrl(
        url,
        base: Uri.parse('https://ednar.duckdns.org'),
      );
      expect(isRemoteAudioPath(resolved), isTrue,
          reason: '$url должен считаться удалённым после резолва');
      expect(resolved, startsWith('https://ednar.duckdns.org/'));
    }
  });

  test('S8: seek по remote-очереди попадает во второе предложение', () async {
    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(
      gateway: gateway,
      durationOf: _fakeDurationOf,
    );
    addTearDown(service.dispose);

    await service.playSentences(_packSentences, _logical);

    // Плеер загрузил первое предложение и играет.
    expect(gateway.loaded, [_packSentences.first]);
    expect(gateway.playCalls, 1);

    // Позиция 4,5 с при длительности 3 с/файл — середина второго файла.
    await service.seek(const Duration(milliseconds: 4500));

    expect(gateway.loaded.last, _packSentences[1]);
    expect(gateway.seeks, [const Duration(milliseconds: 1500)]);
  });

  test('S8: seekAndPlay по remote-очереди загружает нужный файл и стартует с него',
      () async {
    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(
      gateway: gateway,
      durationOf: _fakeDurationOf,
    );
    addTearDown(service.dispose);

    await service.playSentences(_packSentences, _logical);
    await service.pause();

    // 7 с — третье предложение, 1 с внутри него.
    await service.seekAndPlay(const Duration(seconds: 7));

    expect(gateway.loaded.last, _packSentences[2]);
    expect(gateway.seeks, [const Duration(seconds: 1)]);
    expect(gateway.playCalls, 2);
  });

  test('S8: seek за концом трека — последний файл, без падения', () async {
    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(
      gateway: gateway,
      durationOf: _fakeDurationOf,
    );
    addTearDown(service.dispose);

    await service.playSentences(_packSentences, _logical);

    await service.seek(const Duration(seconds: 99));

    expect(gateway.loaded.last, _packSentences.last);
  });
}
