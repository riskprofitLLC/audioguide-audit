// AppInitializer: успех не оставляет ошибки, сбой сервиса попадает
// в lastError и в лог со стеком, повтор («Повторить» на баннере)
// сбрасывает прошлую ошибку и заносит новую.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/services/app_initializer.dart';
import 'package:island_guide/core/services/database_service.dart';

/// Канал path_provider: подменяем каталог документов, от которого
/// зависит открытие SQLite (в тестах плагин не зарегистрирован).
const MethodChannel _pathProviderChannel = MethodChannel(
  'plugins.flutter.io/path_provider',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Directory? tempDir;

  // Каталог документов для следующего initialize(): null — «платформенная
  // ошибка» (MissingPluginException), иначе путь к файлу вместо каталога.
  void stubDocumentsDir(Object? response) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return response;
      }
      return null;
    });
  }

  void useTempDocumentsDir() {
    stubDocumentsDir(tempDir!.path);
  }

  // Каталог базы создать нельзя: «документы» — это обычный файл.
  void breakDocumentsDir() {
    final blocker = File('${tempDir!.path}/blocker');
    blocker.writeAsStringSync('не каталог');
    stubDocumentsDir(blocker.path);
  }

  setUp(() {
    AppInitializer.lastError = null;
    tempDir = Directory.systemTemp.createTempSync('app_init_test_');
    useTempDocumentsDir();
  });

  tearDown(() {
    DatabaseService.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);
    tempDir?.deleteSync(recursive: true);
    tempDir = null;
    AppInitializer.lastError = null;
  });

  test('успешная инициализация оставляет lastError пустым', () async {
    final logs = await captureLogs(AppInitializer.initialize);

    expect(AppInitializer.lastError, isNull);
    expect(DatabaseService.instance.isOpen, isTrue);
    expect(logText(logs), contains('SQLite database initialized'));
  });

  test('повторный initialize не переоткрывает базу и не даёт ошибки', () async {
    await AppInitializer.initialize();
    await AppInitializer.initialize();

    expect(AppInitializer.lastError, isNull);
    expect(DatabaseService.instance.isOpen, isTrue);
  });

  test('сбой сервиса попадает в lastError и в лог со стеком', () async {
    breakDocumentsDir();

    final logs = await captureLogs(AppInitializer.initialize);

    expect(AppInitializer.lastError, isA<FileSystemException>());
    expect(DatabaseService.instance.isOpen, isFalse);

    final text = logText(logs);
    expect(text, contains('Ошибка инициализации'));
    expect(text, contains('ERROR DETAILS'));
    // Стек обязателен: без него баннер и лог не говорят, где упало.
    expect(text, contains('STACK'));
  });

  test('ошибка платформенного канала тоже доходит до lastError', () async {
    // Плагин не ответил (getApplicationDocumentsDirectory → null):
    // путь к каталогу неизвестен, сервис обязан сообщить об этом.
    stubDocumentsDir(null);

    final logs = await captureLogs(AppInitializer.retry);

    expect(logText(logs), contains('Ошибка повторной инициализации'));
    expect(AppInitializer.lastError, isNotNull);
  });

  test('retry после сбоя успехом очищает ошибку', () async {
    breakDocumentsDir();

    await captureLogs(AppInitializer.initialize);
    expect(AppInitializer.lastError, isNotNull);

    useTempDocumentsDir();

    final result = await AppInitializer.retry();

    expect(result, isNull);
    expect(AppInitializer.lastError, isNull);
  });

  test('retry при повторном сбое ставит новую ошибку вместо прошлой', () async {
    breakDocumentsDir();

    AppInitializer.lastError = StateError('предыдущий сбой');

    final logs = await captureLogs(AppInitializer.retry);

    final result = AppInitializer.lastError;

    expect(logText(logs), contains('Ошибка повторной инициализации'));
    expect(result, isA<FileSystemException>());
    // Прошлая ошибка сброшена, а не сохранена.
    expect(result, isNot(StateError('предыдущий сбой')));
    expect(AppInitializer.lastError, result);
  });
}

/// Склеивает строки лога в один текст для поиска подстрок.
String logText(List<String> lines) => lines.join(String.fromCharCode(10));

/// Ловит вывод [AppLogger] (он печатает через `print`) на время
/// выполнения [body] и возвращает строки лога.
Future<List<String>> captureLogs(Future<void> Function() body) async {
  final lines = <String>[];

  await runZoned(
    () async => body(),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        lines.add(line);
      },
    ),
  );

  return lines;
}