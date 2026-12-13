// N-F17: общая длительность трека в UI не «прыгает» посреди воспроизведения.
// Раньше шкала сначала показывала оценку audioMs (с межпредложенческими
// паузами), а по завершении замера длительностей файлов — сумму файлов
// (без пауз): цифра менялась рывком (534 с → 496 с на gemiler/poi-11).

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/audio_player_service.dart';

import 'fakes/fake_audio_gateway.dart';

void main() {
  group('N-F17: стабильная длительность трека', () {
    late FakeAudioGateway gateway;

    test(
        'длительности из пака подставлены сразу — total равен сумме '
        'с первого события и не меняется',
        () async {
      gateway = FakeAudioGateway();
      final service = AudioPlayerService(
        gateway: gateway,
        // Без замера по байтам: длительности приходят только из пака.
        durationOf: (_) async => null,
      );
      addTearDown(service.dispose);

      final durations = <Duration?>[];
      final sub = service.durationStream.listen(durations.add);
      addTearDown(sub.cancel);

      await service.playSentences(
        ['p/001.mp3', 'p/002.mp3', 'p/003.mp3'],
        'p.mp3',
        totalDuration: const Duration(seconds: 534), // audioMs с паузами
        sentenceDurations: const [
          Duration(seconds: 160),
          Duration(seconds: 170),
          Duration(seconds: 166),
        ],
      );
      await pumpEventQueue();

      // Сумма длительностей пака (а не оценка audioMs) — и с первого
      // опубликованного значения, и в конце.
      expect(durations, isNotEmpty);
      expect(durations.where((d) => d != null), isNot(contains(const Duration(seconds: 534))));
      expect(durations.last, const Duration(seconds: 496));

      // События длительности во время воспроизведения не меняют total.
      gateway.emitDuration(const Duration(seconds: 160));
      await pumpEventQueue();
      expect(durations.last, const Duration(seconds: 496));
    });

    test('замер по байтам: total не публикует оценку audioMs, пока замер не завершён, затем — сумму и стабильно',
        () async {
      gateway = FakeAudioGateway();
      final service = AudioPlayerService(
        gateway: gateway,
        durationOf: (path) async => switch (path) {
          'p/001.mp3' => const Duration(seconds: 10),
          'p/002.mp3' => const Duration(seconds: 20),
          'p/003.mp3' => const Duration(seconds: 30),
          _ => null,
        },
      );
      addTearDown(service.dispose);

      final durations = <Duration?>[];
      final sub = service.durationStream.listen(durations.add);
      addTearDown(sub.cancel);

      await service.playSentences(
        ['p/001.mp3', 'p/002.mp3', 'p/003.mp3'],
        'p.mp3',
        totalDuration: const Duration(seconds: 534), // audioMs с паузами (завышен)
      );
      await pumpEventQueue();

      // Оценка 534 с НЕ была опубликована ни разу — только сумма файлов.
      expect(durations, isNot(contains(const Duration(seconds: 534))));
      expect(durations.last, const Duration(seconds: 60));

      // Поздние события длительности (web-предложения) не меняют total.
      gateway.emitDuration(const Duration(seconds: 10));
      await pumpEventQueue();
      expect(durations.last, const Duration(seconds: 60));
    });

    test('remote-файлы без длительностей пака: после prefetch — стабильный фолбэк на audioMs, дозамер на seek не меняет total',
        () async {
      gateway = FakeAudioGateway();
      final service = AudioPlayerService(
        gateway: gateway,
        // Remote-файлы замеряются лениво (на seek), как в проде.
        durationOf: (path) async => switch (path) {
          '/audioguide/audio-store/en-US/p/001.mp3' => const Duration(seconds: 10),
          '/audioguide/audio-store/en-US/p/002.mp3' => const Duration(seconds: 20),
          _ => null,
        },
      );
      addTearDown(service.dispose);

      final durations = <Duration?>[];
      final sub = service.durationStream.listen(durations.add);
      addTearDown(sub.cancel);

      await service.playSentences(
        [
          '/audioguide/audio-store/en-US/p/001.mp3',
          '/audioguide/audio-store/en-US/p/002.mp3',
        ],
        'p.mp3',
        totalDuration: const Duration(seconds: 42), // audioMs с паузами
      );
      await pumpEventQueue();

      // Prefetch remote не замеряет (N3) — после него стабильный фолбэк.
      expect(durations.last, const Duration(seconds: 42));

      // Seek замеряет remote-длительности (все стали известны: сумма 30 с),
      // но total не «прыгает» с 42 на 30 — зафиксировано первое опубликованное.
      await service.seek(const Duration(seconds: 15));
      await pumpEventQueue();

      expect(durations.last, const Duration(seconds: 42));
    });
  });
}
