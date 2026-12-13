// Тесты подсчёта длительности MP3 по байтам файла.
//
// Эталон — файлы-предложения посегментной озвучки (единого mp3 точки в
// контенте нет, 35-й проход): их длительноости записаны в manifest.json
// (ffprobe) и сравниваются с подсчётом по байтам.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/mp3_duration.dart';
import 'package:island_guide/features/audio/services/pack_audio_fetcher.dart';

const String _trackDir = 'content/fethiye/gemiler/audio/way/poi-01';

void main() {
  // Инвариант (Б14, замечание Sonnet): длительность, вычисленная
  // из байтов MP3, должна совпадать с длительностью из манифеста
  // (её пишет ffprobe) с допуском на разницу метрик битрейта.
  // Берём несколько предложений трека, а не все — тест обязан быть
  // быстрым.
  final manifest = jsonDecode(
    File('$_trackDir/manifest.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  final sentences = (manifest['sentences'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .where((s) => (s['duration_ms'] as int) > 0)
      .take(4)
      .toList();

  group('mp3DurationFromBytes', () {
    for (final sentence in sentences) {
      test('${sentence['file']} ≈ ${sentence['duration_ms']} мс', () {
        final file = File('$_trackDir/${sentence['file']}');
        final bytes = Uint8List.fromList(file.readAsBytesSync());

        final duration = mp3DurationFromBytes(bytes);

        expect(duration, isNotNull);

        // Допуск: 2% + 500 мс (заполнение последнего фрейма,
        // VBR-заголовок vs ffprobe).
        final reference = sentence['duration_ms'] as int;
        final tolerance = (reference * 0.02).round() + 500;

        expect(
          (duration!.inMilliseconds - reference).abs(),
          lessThanOrEqualTo(tolerance),
          reason: 'длительность из байтов должна совпадать с duration_ms '
              'манифеста (эталон ffprobe) в пределах допуска',
        );
      });
    }

    test('пустые данные → null', () {
      expect(mp3DurationFromBytes(Uint8List(0)), isNull);
    });

    test('мусор без синка → null', () {
      final garbage = Uint8List.fromList(List.filled(64, 0x55));
      expect(mp3DurationFromBytes(garbage), isNull);
    });

    test('обрезанный последний фрейм не считается (P2)', () {
      // MPEG1 Layer III, 128 kbps, 44100 Гц → фрейм 417 байт,
      // 1152 сэмплов.
      final header = <int>[0xFF, 0xFB, 0x90, 0x00];

      final frame = Uint8List(417)..setRange(0, 4, header);

      final bytes = Uint8List(417 * 2 + 100)
        ..setRange(0, 417, frame)
        ..setRange(417, 834, frame)
        ..setRange(834, 838, header);

      final duration = mp3DurationFromBytes(bytes)!;

      // 2 полных фрейма × 1152 / 44100 ≈ 52 мс (без фикса было бы 78).
      expect(duration.inMilliseconds, 52);
    });
  });

  group('audioDurationOf (кеш по URL, TASK A1)', () {
    // Аудио в бандл не входит: длительность remote-файла считается по
    // байтам из кеша/сети. Фейковый fetcher отдаёт байты реального
    // файла-предложения с диска и считает обращения.
    late _CountingFetcher fetcher;

    setUp(() {
      clearMp3DurationCache();
      fetcher = _CountingFetcher(
        File('$_trackDir/${sentences.first['file']}').readAsBytesSync(),
      );
    });

    test('повторный вызов того же URL не перечитывает файл', () async {
      const url =
          'https://app.test/audioguide/audio-store/ru-RU/fethiye/gemiler/way/poi-01/001.mp3';

      expect(mp3DurationCacheSize, 0);

      final first = await audioDurationOf(url, fetcher: fetcher);
      final second = await audioDurationOf(url, fetcher: fetcher);

      expect(first, isNotNull);
      expect(second, first);
      expect(fetcher.calls, 1, reason: 'второй вызов — из кеша');
      expect(mp3DurationCacheSize, 1);
    });

    test('недоступный файл кешируется как null', () async {
      final empty = _CountingFetcher(null);
      const url = 'https://app.test/audioguide/audio-store/ru-RU/x/y/z/001.mp3';

      final first = await audioDurationOf(url, fetcher: empty);
      final second = await audioDurationOf(url, fetcher: empty);

      expect(first, isNull);
      expect(second, isNull);
      expect(empty.calls, 1);
      expect(mp3DurationCacheSize, 1);
    });
  });
}


/// Фейковый fetcher: отдаёт заранее заданные байты (или null),
/// считает обращения.
class _CountingFetcher extends PackAudioFetcher {
  _CountingFetcher(this._bytes);

  final Uint8List? _bytes;
  int calls = 0;

  @override
  Future<Uint8List?> ensureCached(String url) async {
    calls++;
    return _bytes;
  }
}
