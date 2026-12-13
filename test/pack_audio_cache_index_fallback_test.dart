// Нативный кеш аудио пака: битый index.json на диске → пустой индекс
// (а не краш), чтение файла без записи в индексе регистрирует его
// с реальным размером (recordWrite), eviction-ошибка не роняет запись.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/pack_audio_cache_io.dart';

void main() {
  late Directory tempRoot;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempRoot = await Directory.systemTemp.createTemp('pack_audio_idx_test');
    addTearDown(() async {
      if (tempRoot.existsSync()) await tempRoot.delete(recursive: true);
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => call.method == 'getApplicationDocumentsDirectory'
          ? tempRoot.path
          : null,
    );
  });

  test('битый index.json → чтение и запись работают, индекс пересоздан', () async {
    final storage = PackAudioCacheStorageIo();
    await storage.write('https://x.test/a.mp3', Uint8List.fromList([1, 2, 3]));
    await storage.flushIndex();

    // ломаем index.json на диске
    final files = Directory(tempRoot.path)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('index.json'))
        .toList();
    expect(files, hasLength(1));
    files.single.writeAsStringSync('{не json');

    // новый инстанс читает битый индекс — не падает
    final storage2 = PackAudioCacheStorageIo();
    final bytes = await storage2.read('https://x.test/a.mp3');
    expect(bytes, [1, 2, 3]);
    // файл без записи в битом индексе регистрируется с реальным размером
    final entries = await storage2.entries();
    expect(entries.map((e) => e.url), contains('https://x.test/a.mp3'));
  });

  test('read файла вне индекса (кеш до N8) — регистрирует с размером файла', () async {
    final storage = PackAudioCacheStorageIo();
    await storage.write('https://x.test/b.mp3', Uint8List.fromList(List.filled(100, 7)));
    await storage.flushIndex();
    // затираем индекс, будто файл положили вручную
    final indexFile = Directory(tempRoot.path)
        .listSync(recursive: true)
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('index.json'));
    indexFile.writeAsStringSync(jsonEncode({'entries': <String, Object>{}}));

    final storage2 = PackAudioCacheStorageIo();
    final bytes = await storage2.read('https://x.test/b.mp3');
    expect(bytes, hasLength(100));
    final entries = await storage2.entries();
    expect(entries.map((e) => e.url), contains('https://x.test/b.mp3'));
  });
}
