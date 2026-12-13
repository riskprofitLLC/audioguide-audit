// Нативное хранилище языковых паков (S3): реальные round-trip'ы в
// временной директории — path_provider мокается на temp dir, файлы
// настоящие. Проверяем read/write/clear и атомарный commit staging → main.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/services/lang_pack_storage_io.dart';

late Directory tempRoot;

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempRoot = await Directory.systemTemp.createTemp('lang_pack_storage_test');
    addTearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return tempRoot.path;
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
  });

  group('LangPackStorageIo: read/write/clear', () {
    test('write → read round-trip, включая вложенный relPath', () async {
      final storage = LangPackStorageIo();
      final bytes = Uint8List.fromList(utf8.encode('{"hello":"мир"}'));

      await storage.write('en-US', 'fethiye/gemiler/poi.json', bytes);

      final read = await storage.read('en-US', 'fethiye/gemiler/poi.json');
      expect(read, isNotNull);
      expect(utf8.decode(read!), '{"hello":"мир"}');
      // Файл лежит по ожидаемому пути внутри documents/lang_packs.
      final file = File(
        '${tempRoot.path}/lang_packs/en-US/fethiye/gemiler/poi.json',
      );
      expect(file.existsSync(), isTrue);
    });

    test('хранилище байтово-прозрачно: битый JSON читается как есть (парсит сервис, не storage)', () async {
      final storage = LangPackStorageIo();
      const corrupt = '{not valid json,,,';
      await storage.write('en-US', 'broken.json', Uint8List.fromList(utf8.encode(corrupt)));

      final read = await storage.read('en-US', 'broken.json');
      expect(utf8.decode(read!), corrupt);
      // Сервис при corrupt-JSON падает на jsonDecode — здесь же байты целы.
      expect(() => jsonDecode(utf8.decode(read)), throwsFormatException);
    });

    test('read несуществующего файла → null, без исключения', () async {
      final storage = LangPackStorageIo();
      expect(await storage.read('en-US', 'no/such/file.json'), isNull);
      // И для локали, которой вообще нет.
      expect(await storage.read('de-DE', 'x.json'), isNull);
    });

    test('write перезаписывает существующий файл', () async {
      final storage = LangPackStorageIo();
      await storage.write('en-US', 'a.json', Uint8List.fromList([1]));
      await storage.write('en-US', 'a.json', Uint8List.fromList([2, 3]));
      expect(await storage.read('en-US', 'a.json'), [2, 3]);
    });

    test('clear удаляет каталог локали целиком, чужие локали не тронуты', () async {
      final storage = LangPackStorageIo();
      await storage.write('en-US', 'a.json', Uint8List.fromList([1]));
      await storage.write('en-US', 'nested/b.json', Uint8List.fromList([2]));
      await storage.write('fr-FR', 'c.json', Uint8List.fromList([3]));

      await storage.clear('en-US');

      expect(await storage.read('en-US', 'a.json'), isNull);
      expect(await storage.read('en-US', 'nested/b.json'), isNull);
      expect(Directory('${tempRoot.path}/lang_packs/en-US').existsSync(), isFalse);
      // Другие локали на месте.
      expect(await storage.read('fr-FR', 'c.json'), [3]);
    });

    test('clear несуществующей локали — тихий no-op', () async {
      final storage = LangPackStorageIo();
      await storage.clear('en-US'); // не должно бросать
      expect(Directory('${tempRoot.path}/lang_packs').existsSync(), isFalse);
    });
  });

  group('LangPackStorageIo.commit (атомарный своп staging → main)', () {
    test('staging переезжает в main, файлы на месте', () async {
      final storage = LangPackStorageIo();
      await storage.write('en-US.staging', 'fethiye/gemiler/poi.json', Uint8List.fromList([9]));

      await storage.commit('en-US.staging', 'en-US', ['fethiye/gemiler/poi.json']);

      expect(await storage.read('en-US', 'fethiye/gemiler/poi.json'), [9]);
      expect(
        Directory('${tempRoot.path}/lang_packs/en-US.staging').existsSync(),
        isFalse,
        reason: 'staging после rename не остаётся',
      );
    });

    test('прежний main уходит в trash и удаляется после успешного rename', () async {
      final storage = LangPackStorageIo();
      await storage.write('en-US', 'old.json', Uint8List.fromList([1]));
      await storage.write('en-US.staging', 'new.json', Uint8List.fromList([2]));

      await storage.commit('en-US.staging', 'en-US', ['new.json']);

      final base = '${tempRoot.path}/lang_packs';
      expect(await storage.read('en-US', 'new.json'), [2]);
      expect(await storage.read('en-US', 'old.json'), isNull);
      expect(Directory('$base/en-US.trash').existsSync(), isFalse);
      expect(Directory('$base/en-US.staging').existsSync(), isFalse);
    });

    test('commit без staging — no-op, прежний main не тронут', () async {
      final storage = LangPackStorageIo();
      await storage.write('en-US', 'old.json', Uint8List.fromList([1]));

      await storage.commit('en-US.staging', 'en-US', const []);

      expect(await storage.read('en-US', 'old.json'), [1]);
    });

    test('commit затирает зависший trash от прошлого падения', () async {
      final storage = LangPackStorageIo();
      final base = '${tempRoot.path}/lang_packs';
      // Имитируем падение прошлого commit: trash остался на диске.
      await Directory('$base/en-US.trash').create(recursive: true);
      await File('$base/en-US.trash/stale.json').writeAsBytes([7]);
      await storage.write('en-US.staging', 'new.json', Uint8List.fromList([2]));

      await storage.commit('en-US.staging', 'en-US', ['new.json']);

      expect(await storage.read('en-US', 'new.json'), [2]);
      expect(File('$base/en-US.trash/stale.json').existsSync(), isFalse);
    });
  });
}
