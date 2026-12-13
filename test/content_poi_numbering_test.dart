// Инвариант нумерации POI (замечание владельца): id точки совпадает
// с её номером на карте. Раньше на Гемилере poi-02 показывался под
// номером 3, а poi-03 — под номером 2: путаница в оглавлении админки,
// путях файлов и подписях. Тест стережёт весь контент каталога.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Все poi.json каталога.
List<File> poiJsonFiles() {
  final files = <File>[];

  for (final region in Directory('content').listSync()) {
    if (region is! Directory) {
      continue;
    }

    for (final location in region.listSync()) {
      if (location is! Directory) {
        continue;
      }

      final poiJson = File('${location.path}/poi.json');

      if (poiJson.existsSync()) {
        files.add(poiJson);
      }
    }
  }

  return files;
}

List<Map<String, dynamic>> readPois(File file) =>
    (jsonDecode(file.readAsStringSync()) as List<dynamic>)
        .cast<Map<String, dynamic>>();

void main() {
  test('id пронумерованных POI совпадает с их number во всём каталоге', () {
    final files = poiJsonFiles();

    expect(files, isNotEmpty, reason: 'каталог контента должен читаться');

    final problems = <String>[];

    for (final file in files) {
      for (final poi in readPois(file)) {
        final id = poi['id'] as String;
        final number = poi['number'] as int?;

        if (number == null) {
          continue;
        }

        final expected = 'poi-${number.toString().padLeft(2, '0')}';

        if (id != expected) {
          problems.add('${file.path}: $id должен быть $expected '
              '(number=$number, «${poi['title']}»)');
        }
      }
    }

    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('id точек уникальны, номера аудио и папок фото согласованы с id', () {
    final problems = <String>[];

    for (final file in poiJsonFiles()) {
      final seen = <String>{};
      // Все id локации — для сверки папок фото (ссылки на кадры в БД).
      final allIds = <String>{};

      for (final poi in readPois(file)) {
        allIds.add(poi['id'] as String);
      }

      for (final poi in readPois(file)) {
        final id = poi['id'] as String;

        if (!seen.add(id)) {
          problems.add('${file.path}: дубль id $id');
        }

        // Номер аудиофайла совпадает с номером id: каталог знает две
        // конвенции — `poi-NN.mp3` и `NN - slug.mp3`.
        final audio = poi['audio'] as String?;

        if (audio != null) {
          final base = audio.split('/').last.replaceAll('.mp3', '');
          final digits = RegExp(r'^(?:poi-)?(\d+)')
              .firstMatch(base)
              ?.group(1);

          final idNumber = int.parse(id.split('-').last);

          if (digits == null || int.parse(digits) != idNumber) {
            problems.add('${file.path}: у $id аудио $audio');
          }
        }

      }

      // Папки фото на диске названы по id точек этой локации: ссылки на
      // кадры живут в БД (poi_images), поэтому сверяем каталог с poi.json.
      final location = file.parent;
      final imagesDir = Directory('${location.path}/images');

      if (!imagesDir.existsSync()) {
        continue;
      }

      for (final way in imagesDir.listSync()) {
        if (way is! Directory) {
          continue;
        }

        for (final poiFolder in way.listSync()) {
          if (poiFolder is! Directory) {
            continue;
          }

          final folderName = poiFolder.uri.pathSegments
              .where((s) => s.isNotEmpty)
              .last;

          if (!allIds.contains(folderName)) {
            problems.add('${file.path}: папка фото $folderName без точки '
                'с таким id');
          }
        }
      }
    }

    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
