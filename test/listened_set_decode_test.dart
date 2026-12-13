import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/services/database_service.dart';
import 'package:island_guide/features/settings/providers/listened_providers.dart';

/// Декодирование сохранённого множества «прослушано» из settings:
/// null/пустая строка → пустое множество, не-список и битый json →
/// тоже пустое (а не краш провайдера).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('island_guide_listened');
    await DatabaseService.instance.initialize(databaseDirectory: tmp.path);
  });

  tearDown(() {
    DatabaseService.instance.close();
    tmp.deleteSync(recursive: true);
  });

  Set<String> readSet() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container.read(listenedSetProvider);
  }

  test('ключа нет — пустое множество', () {
    expect(readSet(), isEmpty);
  });

  test('пустая строка — пустое множество', () {
    DatabaseService.instance.execute(
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('listened_pois', '')",
    );
    expect(readSet(), isEmpty);
  });

  test('валидный json-список — множество строк', () {
    DatabaseService.instance.execute(
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('listened_pois', '[\"gemiler/poi-01\",\"gemiler/poi-02\"]')",
    );
    expect(readSet(), {'gemiler/poi-01', 'gemiler/poi-02'});
  });

  test('не-строковые элементы отфильтровываются', () {
    DatabaseService.instance.execute(
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('listened_pois', '[\"a\", 5, null, \"b\"]')",
    );
    expect(readSet(), {'a', 'b'});
  });

  test('json не список (объект) — пустое множество', () {
    DatabaseService.instance.execute(
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('listened_pois', '{\"a\":1}')",
    );
    expect(readSet(), isEmpty);
  });

  test('битый json — пустое множество, без исключения', () {
    DatabaseService.instance.execute(
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('listened_pois', '[не json')",
    );
    expect(readSet(), isEmpty);
  });
}
