import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/core/services/database_service.dart';
import 'package:island_guide/features/favorites/controllers/favorites_controller.dart';
import 'package:island_guide/features/favorites/services/favorites_store.dart';

/// Контракт removeAll: пустой список — ранний выход без записи,
/// успех — состояние и хранилище синхронны, сбой записи — только лог.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('island_guide_fav_rm');
  });

  tearDown(() {
    DatabaseService.instance.close();
    tmp.deleteSync(recursive: true);
  });

  Future<FavoritesController> makeController() async {
    await DatabaseService.instance.initialize(databaseDirectory: tmp.path);
    final controller = FavoritesController(
      FavoritesStore(database: DatabaseService.instance),
    );
    await controller.load();
    return controller;
  }

  test('removeAll с пустым списком — ранний выход, состояние не тронуто', () async {
    final controller = await makeController();
    await controller.toggle('poi-01');
    await controller.removeAll(const []);
    expect(controller.isFavorite('poi-01'), isTrue);
    expect(await FavoritesStore(database: DatabaseService.instance).loadFavoriteIds(), {'poi-01'});
  });

  test('removeAll удаляет ключи из состояния и из хранилища', () async {
    final controller = await makeController();
    await controller.toggle('poi-01');
    await controller.toggle('poi-02');
    await controller.toggle('trail-01');

    await controller.removeAll(['poi-01', 'trail-01']);

    expect(controller.isFavorite('poi-01'), isFalse);
    expect(controller.isFavorite('trail-01'), isFalse);
    expect(controller.isFavorite('poi-02'), isTrue);
    expect(
      await FavoritesStore(database: DatabaseService.instance).loadFavoriteIds(),
      {'poi-02'},
    );
  });

  test('removeAll с несуществующими ключами — no-op', () async {
    final controller = await makeController();
    await controller.toggle('poi-01');
    await controller.removeAll(['poi-99']);
    expect(controller.isFavorite('poi-01'), isTrue);
  });

  test('сбой записи в хранилище не роняет removeAll: состояние меняется, исключения нет', () async {
    final controller = await makeController();
    await controller.toggle('poi-01');
    await controller.toggle('poi-02');
    // ломаем хранилище: закрываем базу под ногами
    DatabaseService.instance.close();
    await controller.removeAll(['poi-01']);
    expect(controller.isFavorite('poi-01'), isFalse);
    expect(controller.isFavorite('poi-02'), isTrue);
  });
}
