// Ссылки на фото точки живут в БД Frankfurt (таблица poi_images): поле
// images из poi.json убрано. Читательские тесты, которым нужны галереи,
// берут кадры отсюда — точно как их отдаёт прокси в /content/location.

import 'dart:io';

import 'package:island_guide/features/content/services/db_content_service.dart';

/// Номер кадра из имени файла (`poi-02-13.jpg` -> 13); имя без номера —
/// в конец (как в миграции tool/migrate_poi_images.py).
int _frameNumber(String name) {
  final match = RegExp(r'-(\d+)\.[A-Za-z0-9]+$').firstMatch(name);
  return match == null ? 1 << 30 : int.parse(match.group(1)!);
}

/// Кадры точки с диска в порядке номеров файлов.
List<String> _framesOf(Directory poiDir, String way, String poiId) {
  final files = poiDir
      .listSync()
      .whereType<File>()
      .map((f) => f.uri.pathSegments.last)
      .toList()
    ..sort((a, b) {
      final byNumber = _frameNumber(a).compareTo(_frameNumber(b));
      return byNumber != 0 ? byNumber : a.compareTo(b);
    });
  return [for (final name in files) '$way/$poiId/$name'];
}

/// Служебные каталоги контента (`_copy` — снимок фото точки отката,
/// `_new`/`_tmp` — черновики) локациями не являются.
bool isContentRegionDir(String name) => !name.startsWith('_');

/// Контент БД локации со ссылками на фото, взятыми с диска.
///
/// Тексты и предложения не заполняем: читатель в этом случае берёт их из
/// бандла, а кадры галерей — из «БД», как на проде.
DbLocationContent dbImagesFromDisk(String island, {String root = 'content'}) {
  final locationDirs = Directory(root)
      .listSync()
      .whereType<Directory>()
      .where((region) =>
          isContentRegionDir(region.uri.pathSegments.where((s) => s.isNotEmpty).last))
      .expand((region) => region.listSync().whereType<Directory>())
      .where((loc) => loc.uri.pathSegments.where((s) => s.isNotEmpty).last ==
          island);

  final images = <String, List<String>>{};

  for (final location in locationDirs) {
    final imagesDir = Directory('${location.path}/images');

    if (!imagesDir.existsSync()) continue;

    for (final wayDir in imagesDir.listSync().whereType<Directory>()) {
      final way = wayDir.uri.pathSegments.where((s) => s.isNotEmpty).last;

      for (final poiDir in wayDir.listSync().whereType<Directory>()) {
        final segments =
            poiDir.uri.pathSegments.where((s) => s.isNotEmpty).toList();
        final poiId = segments.last;
        final frames = _framesOf(poiDir, way, poiId);

        if (frames.isNotEmpty) images[poiId] = frames;
      }
    }
  }

  return DbLocationContent(
    island: island,
    lang: 'ru-RU',
    sentences: const [],
    texts: const {},
    stress: const [],
    images: images,
  );
}