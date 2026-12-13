// OR-48: точка отката фото (content/_copy) не должна попадать в данные
// читателя. Снимок повторяет имена точек боевого каталога, поэтому сканер
// локаций по имени мог бы взять кадры «БД» из бэкапа — тест строит дерево-фантом
// во временном каталоге и проверяет, что служебный регион `_copy` игнорируется.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/db_images_from_disk.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('db_images_scan');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  void putPhoto(String region, String poiId, String name) {
    final dir = Directory('${tmp.path}/$region/gemiler/images/way/$poiId')
      ..createSync(recursive: true);
    File('${dir.path}/$name').writeAsStringSync(name);
  }

  test('боевой каталог локации читается', () {
    putPhoto('fethiye', 'poi-01', 'poi-01-1.jpg');

    final content = dbImagesFromDisk('gemiler', root: tmp.path);

    expect(content.images.keys, ['poi-01']);
    expect(content.images['poi-01'], ['way/poi-01/poi-01-1.jpg']);
  });

  test('снимок _copy не отдаёт кадры и не добавляет точки', () {
    putPhoto('fethiye', 'poi-01', 'poi-01-1.jpg');
    // Снимок точки отката: та же точка + лишняя, которой в бою нет.
    putPhoto('_copy', 'poi-01', 'poi-01-1.jpg');
    putPhoto('_copy', 'poi-77', 'poi-77-1.jpg');

    final content = dbImagesFromDisk('gemiler', root: tmp.path);

    expect(content.images.containsKey('poi-77'), isFalse,
        reason: 'снимок content/_copy — не источник кадров читателя');
    expect(content.images['poi-01'], ['way/poi-01/poi-01-1.jpg']);
  });

  test('предикат служебных каталогов контента', () {
    expect(isContentRegionDir('fethiye'), isTrue);
    expect(isContentRegionDir('_copy'), isFalse);
    expect(isContentRegionDir('_new'), isFalse);
  });
}