// S6 (аудит #2): bay/poi-19 — bundle (31 файл) vs БД (32 строки).
//
// Причина расхождения: в тексте-источнике стоял артефакт склейки
// «штормов .Переведите» (точка НЕ suivi пробелом), поэтому сплиттер
// предложений склеил 7-е и 8-е предложения БД в один файл 007.mp3.
// Текст исправлен (штормов. Переведите), но разбить 007.mp3 на два
// файла без перезвучки нельзя — потому bundle остаётся 31-файловым,
// а счётчик в БД (источник правды) — 32. Этот тест фиксирует:
// артефакта « .» больше нет ни в одном bundle-файле точки, а счётчики
// bundle (manifest/poi.json) консистентны между собой.
//
// TASK G (01.12.2026): текстов text/*.md и поля description в poi.json
// нет — артефакт ищется только в манифесте озвучки (единственный текст
// в бандле).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bay/poi-19: нет артефакта склейки « .», счётчики bundle консистентны', () {
    const dir = 'content/fethiye/bay';

    final manifest =
        jsonDecode(File('$dir/audio/no-way/poi-19/manifest.json').readAsStringSync())
            as Map<String, dynamic>;
    final sentences = (manifest['sentences'] as List).cast<Map<String, dynamic>>();

    final poiJson = (jsonDecode(File('$dir/poi.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((p) => p['id'] == 'poi-19');

    // Артефакт склейки убран из всех bundle-файлов точки.
    for (final s in sentences) {
      expect(s['text'], isNot(contains(' .')), reason: 'манифест: ${s['n']}');
    }

    // Счётчики bundle консистентны: файлов = записей манифеста = audioSentences.
    final files = Directory('$dir/audio/no-way/poi-19')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.mp3'))
        .length;

    expect(sentences.length, files);
    expect(poiJson['audioSentences'], sentences.length);
  });
}
