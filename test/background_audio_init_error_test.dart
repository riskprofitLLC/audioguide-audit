// Error-path модуля фонового аудио: при падении платформенного канала
// path_provider (недоступная documents dir) cachedRemoteAudioSource
// пробрасывает исключение наружу — вызывающий решает, глушить ли его.
// Отдельный файл: мок path_provider здесь конфликтовал бы с успешными
// round-trip'ами кеша в background_audio_io_test.dart.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/background_audio_io.dart';

void main() {
  test('cachedRemoteAudioSource пробрасывает PlatformException канала path_provider', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        throw PlatformException(code: 'UNAVAILABLE', message: 'no documents dir');
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
    });

    await expectLater(
      cachedRemoteAudioSource('https://app.test/x/001.mp3', Uint8List.fromList([1])),
      throwsA(isA<PlatformException>()),
    );
  });
}
