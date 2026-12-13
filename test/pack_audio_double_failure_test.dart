// N7-A3 (аудит 7): двойной сбой хранилища — и documents dir, и временный
// каталог недоступны (оба — файлы). cachedRemoteAudioSource обязан бросить
// явный StateError (UI покажет «Не удалось воспроизвести аудио»), а не
// разыменовать null (TypeError).

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/background_audio_io.dart';


void main() {
  test('двойной сбой кеша → StateError, не TypeError', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final root = await Directory.systemTemp.createTemp('pack_audio_double_fail');
    addTearDown(() async {
      if (root.existsSync()) {
        await root.delete(recursive: true);
      }
    });
    final docsBlocker = File('${root.path}/docs')..writeAsBytesSync([0]);
    final tempBlocker = File('${root.path}/tmp')..writeAsBytesSync([0]);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return docsBlocker.path;
        }
        if (call.method == 'getTemporaryDirectory') {
          return tempBlocker.path;
        }
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
    });

    const url = 'https://h/audio-store/en-US/fethiye/gemiler/no-way/poi-01/001.mp3';
    final bytes = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 1, 2, 3]);

    await expectLater(
      cachedRemoteAudioSource(url, bytes),
      throwsA(
        allOf(
          isA<StateError>(),
          predicate(
            (e) => e.toString().contains(url),
            'текст ошибки несёт URL файла',
          ),
        ),
      ),
    );
  });
}
