// N8: PackAudioFetcher.purgeLocaleAudio — чистит из кеша только аудио
// указанной локали пака (по сегменту пути URL), чужие записи на месте.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:island_guide/features/audio/services/pack_audio_cache.dart';
import 'package:island_guide/features/audio/services/pack_audio_fetcher.dart';


class _MapStorage implements PackAudioCacheStorage {
  final Map<String, Uint8List> map = {};
  int now = 0;

  @override
  Future<void> flushIndex() async {}

  @override
  Future<Uint8List?> read(String url) async => map[url];

  @override
  Future<void> write(String url, Uint8List bytes) async {
    map[url] = bytes;
  }

  @override
  Future<bool> has(String url) async => map.containsKey(url);

  @override
  Future<String?> cachedFilePath(String url) async => null;

  @override
  Future<bool> delete(String url) async => map.remove(url) != null;

  @override
  Future<List<PackAudioCacheEntry>> entries() async => [
        for (final e in map.entries)
          PackAudioCacheEntry(url: e.key, sizeBytes: e.value.length, lastAccessMs: now++),
      ];

  @override
  Future<int> clearAll() async {
    final n = map.length;
    map.clear();
    return n;
  }
}


class _NoNetworkClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw Exception('сети в этом тесте нет');
  }
}


void main() {
  test('purgeLocaleAudio удаляет только URL локали пака', () async {
    final storage = _MapStorage();
    final fetcher = PackAudioFetcher(storage: storage, client: _NoNetworkClient());
    storage.map.addAll({
      'https://h/audio-store/en-US/fethiye/gemiler/no-way/poi-01/001.mp3': Uint8List(1),
      'https://h/audio-store/en-US/lykia/kekova/no-way/poi-02/001.mp3': Uint8List(1),
      'https://h/audio-store/ru-RU/fethiye/gemiler/no-way/poi-01/001.mp3': Uint8List(1),
    });

    final removed = await fetcher.purgeLocaleAudio('en-US');

    expect(removed, 2);
    expect(storage.map.keys, [
      'https://h/audio-store/ru-RU/fethiye/gemiler/no-way/poi-01/001.mp3',
    ]);
  });

  test('purgeLocaleAudio без совпадений — 0, кеш не тронут', () async {
    final storage = _MapStorage();
    final fetcher = PackAudioFetcher(storage: storage, client: _NoNetworkClient());
    storage.map['https://h/audio-store/ru-RU/a/001.mp3'] = Uint8List(1);

    expect(await fetcher.purgeLocaleAudio('en-US'), 0);
    expect(storage.map, hasLength(1));
  });

  test('purgeLocaleAudio при падающем хранилище — 0, без исключения (best-effort)', () async {
    final fetcher = PackAudioFetcher(
      storage: _ThrowingEntriesStorage(),
      client: _NoNetworkClient(),
    );
    expect(await fetcher.purgeLocaleAudio('en-US'), 0);
  });
}


/// Хранилище, у которого entries() падает (битый индекс/кеш).
class _ThrowingEntriesStorage extends _MapStorage {
  @override
  Future<List<PackAudioCacheEntry>> entries() async =>
      throw StateError('битый индекс кеша');
}
