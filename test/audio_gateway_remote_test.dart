// Удалённое аудио языкового пака в JustAudioGateway: офлайн без кеша —
// StateError с внятным текстом; resolveAudioUrl резолвит относительный
// путь пака в абсолютный URL хоста.


import 'package:flutter/foundation.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:island_guide/features/audio/services/audio_gateway.dart';
import 'package:island_guide/features/audio/services/audio_url.dart';
import 'package:island_guide/features/audio/services/pack_audio_fetcher.dart';

/// Фетчер без сети и без кеша: всегда null (офлайн).
class _OfflineFetcher implements PackAudioFetcher {
  @override
  Future<Uint8List?> ensureCached(String url) async => null;

  final _fetching = ValueNotifier<bool>(false);

  @override
  ValueNotifier<bool> get fetchingListenable => _fetching;

  @override
  Future<Uint8List?> readCached(String url) async => null;

  @override
  Future<bool> isCached(String url) async => false;

  @override
  Future<int> purgeLocaleAudio(String packLocale) async => 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveAudioUrl / isRemoteAudioPath', () {
    test('относительный путь пака резолвится в абсолютный URL', () {
      // Явная база: дефолт под тестом пустой (V1 audit-code2).
      final resolved = resolveAudioUrl(
        '/audioguide/audio-store/en-US/x.mp3',
        base: audioBaseForOrigin('https://ednar.duckdns.org'),
      );
      expect(isRemoteAudioPath(resolved), isTrue);
      expect(resolved, startsWith('http'));
      expect(resolved, endsWith('/audioguide/audio-store/en-US/x.mp3'));
    });

    test('абсолютный URL остаётся как есть', () {
      const url = 'https://cdn.test/audio.mp3';
      expect(resolveAudioUrl(url), url);
      expect(isRemoteAudioPath(url), isTrue);
    });

    test('ассет бандла — не remote', () {
      expect(isRemoteAudioPath('assets/content/x.mp3'), isFalse);
    });
  });

  group('JustAudioGateway.setAsset — remote офлайн', () {
    test('нет байтов в кеше → StateError «недоступно (офлайн…)»', () async {
      final gateway = JustAudioGateway(
        player: AudioPlayer(),
        fetcher: _OfflineFetcher(),
      );
      addTearDown(gateway.dispose);
      expect(
        () => gateway.setAsset('/audioguide/audio-store/en-US/gemiler/poi-01/001.mp3'),
        throwsA(
          predicate(
            (e) =>
                e is StateError &&
                e.toString().contains('офлайн') &&
                e.toString().contains('audio-store'),
          ),
        ),
      );
    });
  });
}
