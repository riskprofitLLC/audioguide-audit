// N3/M11: открытие страницы точки (prepareSentences) и старт трека
// (playSentences) НЕ скачивают весь трек языкового пакета — только
// играемый файл (+ look-ahead максимум на 1 файл). Длительности
// remote-файлов берутся из пака (PackAudioFile.durationMs →
// sentenceDurations), без скачки; без них — ленивая замерка на первом
// seek, причём только до целевой позиции.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/audio_player_service.dart';

import 'fakes/fake_audio_gateway.dart';

/// URL предложений из языкового пака (root-относительные, как в audio-store).
const List<String> _packSentences = <String>[
  '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/001.mp3',
  '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/002.mp3',
  '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/003.mp3',
  '/audioguide/audio-store/en-US/fethiye/gemiler/way/poi-01/004.mp3',
];

/// Логический путь трека — как Poi.audioAssetPath (идентификатор).
const String _logical = 'content/fethiye/gemiler/audio/way/poi-01.mp3';

/// durationOf-инъекция, считающая вызовы: в prod для remote-путей она
/// скачивает файл (audioDurationOf → ensureCached), поэтому число вызовов
/// == числу реально скачанных файлов.
class _CountingDurationOf {
  final List<String> calls = [];

  Future<Duration?> call(String path) async {
    calls.add(path);
    return const Duration(seconds: 3);
  }
}

void main() {
  test('N3: prepareSentences (открытие страницы точки) не замеряет/не качает remote-файлы очереди',
      () async {
    final gateway = FakeAudioGateway();
    final durationOf = _CountingDurationOf();
    final service = AudioPlayerService(
      gateway: gateway,
      durationOf: durationOf.call,
    );
    addTearDown(service.dispose);

    await service.prepareSentences(_packSentences, _logical);
    await pumpEventQueue();

    // Ни одного замера — значит, ни одного скачанного файла, кроме
    // загруженного в плеер первого предложения.
    expect(durationOf.calls, isEmpty,
        reason: 'prefetch длительностей не должен скачивать весь трек');
    expect(gateway.loaded, [_packSentences.first]);
  });

  test('N3: playSentences играет по одному файлу, look-ahead — максимум 1 файл вперёд',
      () async {
    final gateway = FakeAudioGateway();
    final durationOf = _CountingDurationOf();
    final service = AudioPlayerService(
      gateway: gateway,
      durationOf: durationOf.call,
    );
    addTearDown(service.dispose);

    await service.playSentences(_packSentences, _logical);
    await pumpEventQueue();

    // Скачан (загружен) только первый файл; замеров remote-файлов нет.
    expect(gateway.loaded, [_packSentences.first]);
    expect(durationOf.calls, isEmpty);

    // Первое предложение доиграло — переход на второе + look-ahead третьего.
    gateway.emitCompleted();
    await pumpEventQueue();

    expect(gateway.loaded.last, _packSentences[1]);
    expect(durationOf.calls, [_packSentences[2]],
        reason: 'look-ahead ровно на одно предложение вперёд');
  });

  test('M11: длительности из пака — без единого замера, total и seek по ним', () async {
    final gateway = FakeAudioGateway();
    final durationOf = _CountingDurationOf();
    final service = AudioPlayerService(
      gateway: gateway,
      durationOf: durationOf.call,
    );
    addTearDown(service.dispose);

    final durations = <Duration?>[];
    final sub = service.durationStream.listen(durations.add);

    await service.playSentences(
      _packSentences,
      _logical,
      sentenceDurations: const [
        Duration(seconds: 3),
        Duration(seconds: 3),
        Duration(seconds: 3),
        Duration(seconds: 3),
      ],
    );
    await pumpEventQueue();

    // Сумма длительностей пака (4 × 3 с) — сразу, без скачки файлов.
    expect(durations.last, const Duration(seconds: 12));
    expect(durationOf.calls, isEmpty);

    // 7,5 с = 3 + 3 + 1,5 внутри третьего файла — seek маппится по паку.
    await service.seek(const Duration(milliseconds: 7500));
    await pumpEventQueue();

    expect(gateway.loaded.last, _packSentences[2]);
    expect(gateway.seeks.last, const Duration(milliseconds: 1500));
    expect(durationOf.calls, isEmpty,
        reason: 'при известных пак-длительностях замер не нужен');

    await sub.cancel();
  });

  test('N3 fallback: без пак-длительностей seek замеряет лениво, только до целевой позиции',
      () async {
    final gateway = FakeAudioGateway();
    final durationOf = _CountingDurationOf();
    final service = AudioPlayerService(
      gateway: gateway,
      durationOf: durationOf.call,
    );
    addTearDown(service.dispose);

    await service.playSentences(_packSentences, _logical);
    await pumpEventQueue();
    expect(durationOf.calls, isEmpty);

    // 4,5 с попадает во второй файл: замерены 001 и 002, 003/004 — нет.
    await service.seek(const Duration(milliseconds: 4500));
    await pumpEventQueue();

    expect(durationOf.calls, [_packSentences[0], _packSentences[1]]);
    expect(gateway.loaded.last, _packSentences[1]);
    expect(gateway.seeks.last, const Duration(milliseconds: 1500));
  });
}
