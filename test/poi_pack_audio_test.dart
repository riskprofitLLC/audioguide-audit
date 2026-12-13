import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/audio/services/audio_gateway.dart';


void main() {
  group('isRemoteAudioPath', () {
    test('http(s) URL — удалённый путь', () {
      expect(isRemoteAudioPath('https://ednar.duckdns.org/audioguide/audio-store/en-US/a.mp3'), isTrue);
      expect(isRemoteAudioPath('http://127.0.0.1:8092/x.mp3'), isTrue);
    });

    test('ассетный путь — не удалённый', () {
      expect(isRemoteAudioPath('content/fethiye/gemiler/audio/way/poi-01/001.mp3'), isFalse);
      expect(isRemoteAudioPath('assets/content/x.mp3'), isFalse);
    });
  });
}
