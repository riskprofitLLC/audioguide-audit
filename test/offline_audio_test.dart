// TASK E1: скачивание всего аудио для офлайна — сбор URL, подсчёт кеша,
// прогресc, отмена, устойчивость к сбоям отдельных файлов.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/audio/services/pack_audio_fetcher.dart';
import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/features/settings/services/offline_audio.dart';

class _FakeFetcher implements PackAudioFetcher {
  _FakeFetcher({this.failOn = const {}});

  final Set<String> failOn;
  final Set<String> cached = {};
  int calls = 0;

  @override
  Future<Uint8List?> ensureCached(String url) async {
    calls++;
    if (failOn.contains(url)) return null;
    cached.add(url);
    return Uint8List(10);
  }

  @override
  Future<bool> isCached(String url) async => cached.contains(url);

  @override
  Future<Uint8List?> readCached(String url) async =>
      cached.contains(url) ? Uint8List(10) : null;

  @override
  Future<int> purgeLocaleAudio(String packLocale) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('countCached считает только закешированные', () async {
    final f = _FakeFetcher();
    f.cached.addAll(['a', 'b']);
    expect(await countCached(['a', 'b', 'c'], fetcher: f), 2);
  });

  test('run скачивает все файлы и отчитывается о прогрессе', () async {
    final f = _FakeFetcher();
    final progress = <int>[];
    final result = await OfflineAudioDownloader().run(
      ['u1', 'u2', 'u3', 'u4'],
      fetcher: f,
      onProgress: (done, total, failed) => progress.add(done),
    );
    expect(result.total, 4);
    expect(result.downloaded, 4);
    expect(result.failed, 0);
    expect(result.cancelled, isFalse);
    expect(progress.last, 4);
    expect(f.cached, {'u1', 'u2', 'u3', 'u4'});
  });

  test('сбойные файлы считаются failed, остальные скачиваются', () async {
    final f = _FakeFetcher(failOn: {'u2'});
    final result = await OfflineAudioDownloader().run(
      ['u1', 'u2', 'u3'],
      fetcher: f,
    );
    expect(result.downloaded, 2);
    expect(result.failed, 1);
  });

  test('collectAllAudioUrls собирает URL всех локаций, сбойная пропускается',
      () async {
    const poi = Poi(
      id: 'poi-01',
      title: 'Точка',
      latitude: 36.0,
      longitude: 29.0,
      audioPath: 'no-way/poi-01.mp3',
      audioSentences: 2,
    );
    final urls = await collectAllAudioUrls((locationId) async {
      if (locationId == kLocationIds.first) {
        throw StateError('нет сети');
      }
      return [poi];
    });
    // Первая локация пропущена, остальные дали по 2 URL.
    expect(urls.length, (kLocationIds.length - 1) * 2);
    expect(urls.every((u) => u.contains('/poi-01/')), isTrue);
  });

  test('fetcher, бросающий исключение, считается как failed', () async {
    final f = _ThrowingFetcher();
    final result = await OfflineAudioDownloader().run(
      ['u1', 'u2'],
      fetcher: f,
    );
    expect(result.failed, 2);
    expect(result.downloaded, 0);
  });

  test('отмена останавливает очередь', () async {
    final f = _FakeFetcher();
    final downloader = OfflineAudioDownloader();
    final result = await downloader.run(
      List.generate(20, (i) => 'u$i'),
      fetcher: f,
      concurrency: 1,
      onProgress: (done, total, failed) {
        if (done == 2) downloader.cancel();
      },
    );
    expect(result.cancelled, isTrue);
    expect(result.downloaded, lessThan(20));
  });
}


class _ThrowingFetcher implements PackAudioFetcher {
  @override
  Future<Uint8List?> ensureCached(String url) async =>
      throw StateError('сеть недоступна');

  @override
  Future<bool> isCached(String url) async => false;

  @override
  Future<Uint8List?> readCached(String url) async => null;

  @override
  Future<int> purgeLocaleAudio(String packLocale) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
