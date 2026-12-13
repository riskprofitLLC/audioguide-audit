// F4 (аудит 6): длительности предложений из манифеста пака сверяются с
// фактическими — при расхождении сверх допуска (10% + 500 мс) берётся
// замеренная, и total перелатчивается, пока по треку не было события
// позиции (дальше N-F17 держит total стабильным). Seek-маппинг читает
// исправленные длительности.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/audio_player_service.dart';

import 'fakes/fake_audio_gateway.dart';


void main() {
  group('durationsDifferBeyondTolerance', () {
    test('в пределах допуска — не расхождение', () {
      expect(
        durationsDifferBeyondTolerance(
          const Duration(seconds: 3),
          const Duration(milliseconds: 2500),
        ),
        isFalse, // 500 мс разницы = допуск
      );
      expect(
        durationsDifferBeyondTolerance(
          const Duration(seconds: 10),
          const Duration(seconds: 9),
        ),
        isFalse, // 1 с = 10% от 10 с — в допуске
      );
    });

    test('сверх допуска — расхождение', () {
      expect(
        durationsDifferBeyondTolerance(
          const Duration(seconds: 3),
          const Duration(seconds: 2),
        ),
        isTrue, // 1 с > max(300 мс, 500 мс)
      );
      expect(
        durationsDifferBeyondTolerance(
          const Duration(seconds: 10),
          const Duration(seconds: 8),
        ),
        isTrue, // 2 с > 1 с
      );
    });
  });

  group('AudioPlayerService: сверка длительностей пака (F4)', () {
    const f1 = 'content/fethiye/gemiler/audio/way/poi-01/001.mp3';
    const f2 = 'content/fethiye/gemiler/audio/way/poi-01/002.mp3';
    const logical = 'content/fethiye/gemiler/audio/way/poi-01.mp3';

    test('расхождение с паком до старта трека перелатчивает total, seek едет по факту',
        () async {
      final gateway = FakeAudioGateway();
      final service = AudioPlayerService(
        gateway: gateway,
        durationOf: (_) async => null, // локальный замер ничего не даёт
      );
      addTearDown(service.dispose);

      final durations = <Duration?>[];
      final sub = service.durationStream.listen(durations.add);
      addTearDown(sub.cancel);

      // Пак врёт: оба файла по 3 с, итого 6 с.
      await service.playSentences(
        [f1, f2],
        logical,
        totalDuration: const Duration(seconds: 6),
        sentenceDurations: const [
          Duration(seconds: 3),
          Duration(seconds: 3),
        ],
      );

      // Первый опубликованный total — сумма из пака (латч).
      expect(durations, contains(const Duration(seconds: 6)));

      // Плеер замерил первый файл: фактически 2 с (расхождение 1 с > 500 мс).
      gateway.emitDuration(const Duration(seconds: 2));
      await pumpEventQueue();

      // До первого события позиции total перелатчен на факт: 2 + 3 = 5 с.
      expect(durations, contains(const Duration(seconds: 5)));
      expect(durations.last, const Duration(seconds: 5));

      // Seek-маппинг читает исправленную длительность: 2.5 с → второй файл.
      await service.seek(const Duration(milliseconds: 2500));
      expect(gateway.loaded.last, f2);
      expect(gateway.seeks.last, const Duration(milliseconds: 500));
    });

    test('после события позиции total не перелатчивается (N-F17), но длительность исправляется',
        () async {
      final gateway = FakeAudioGateway();
      final service = AudioPlayerService(
        gateway: gateway,
        durationOf: (_) async => null,
      );
      addTearDown(service.dispose);

      final durations = <Duration?>[];
      final sub = service.durationStream.listen(durations.add);
      addTearDown(sub.cancel);

      await service.playSentences(
        [f1, f2],
        logical,
        totalDuration: const Duration(seconds: 6),
        sentenceDurations: const [
          Duration(seconds: 3),
          Duration(seconds: 3),
        ],
      );
      expect(durations.last, const Duration(seconds: 6));

      // Старт трека: позиция пошла — дальше total не прыгает.
      gateway.emitPosition(const Duration(milliseconds: 500));
      await pumpEventQueue();

      // Первый файл доиграл (факт 2 с вместо паковских 3 с) — переход ко второму.
      gateway.emitDuration(const Duration(seconds: 2));
      gateway.emitCompleted();
      await pumpEventQueue();
      expect(gateway.loaded.last, f2);

      // Второй файл фактически 1 с (пак: 3 с) — расхождение есть, но total
      // уже не перелатчивается после старта трека.
      gateway.emitDuration(const Duration(seconds: 1));
      await pumpEventQueue();

      expect(durations.last, const Duration(seconds: 6),
          reason: 'после события позиции латч total не меняется');

      // А seek-маппинг при этом видит исправленные длительности:
      // 2 с (факт f1) + 1 с (факт f2) — позиция 2.5 с попадает во второй файл.
      await service.seek(const Duration(milliseconds: 2500));
      expect(gateway.loaded.last, f2);
      expect(gateway.seeks.last, const Duration(milliseconds: 500));
    });

    test('длительность в пределах допуска — значение пака остаётся', () async {
      final gateway = FakeAudioGateway();
      final service = AudioPlayerService(
        gateway: gateway,
        durationOf: (_) async => null,
      );
      addTearDown(service.dispose);

      final durations = <Duration?>[];
      final sub = service.durationStream.listen(durations.add);
      addTearDown(sub.cancel);

      await service.playSentences(
        [f1, f2],
        logical,
        totalDuration: const Duration(seconds: 6),
        sentenceDurations: const [
          Duration(seconds: 3),
          Duration(seconds: 3),
        ],
      );

      // Фактически 2.8 с против паковских 3 с — в допуске (500 мс).
      gateway.emitDuration(const Duration(milliseconds: 2800));
      await pumpEventQueue();

      expect(durations.last, const Duration(seconds: 6),
          reason: 'расхождение в допуске — латч не трогаем');
    });
  });
}
