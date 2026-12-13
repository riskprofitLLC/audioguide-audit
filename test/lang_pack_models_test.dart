// Модели языкового пака: fromJson с缺失/дефолтными полями, невалидные
// структуры (не-map вместо map), LangPackDigestException, sealed-состояния.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/lang_pack.dart';

void main() {
  group('PackAudioFile.fromJson', () {
    test('полная запись', () {
      final f = PackAudioFile.fromJson({'n': 3, 'url': '/a/003.mp3', 'durationMs': 21000});
      expect(f.n, 3);
      expect(f.url, '/a/003.mp3');
      expect(f.durationMs, 21000);
    });

    test('durationMs отсутствует → 0; n как double → int', () {
      final f = PackAudioFile.fromJson({'n': 2.0, 'url': '/a/002.mp3'});
      expect(f.n, 2);
      expect(f.durationMs, 0);
    });
  });

  group('PackPoiEntry.fromJson', () {
    test('минимум — только id, остальное null/[]', () {
      final e = PackPoiEntry.fromJson({'id': 'poi-01'});
      expect(e.id, 'poi-01');
      expect(e.title, isNull);
      expect(e.description, isNull);
      expect(e.text, isNull);
      expect(e.audio, isNull);
      expect(e.audioSentences, isNull);
      expect(e.audioMs, isNull);
      expect(e.audioFiles, isEmpty);
    });

    test('audioFiles отсутствует → const [], есть — парсится; audioSentences double → int', () {
      final e = PackPoiEntry.fromJson({
        'id': 'poi-02',
        'audioSentences': 4.0,
        'audioMs': 42000,
        'audioFiles': [
          {'n': 1, 'url': '/a/001.mp3', 'durationMs': 21000},
          {'n': 2, 'url': '/a/002.mp3'},
        ],
      });
      expect(e.audioSentences, 4);
      expect(e.audioFiles, hasLength(2));
      expect(e.audioFiles[1].durationMs, 0);
    });

    // L9 аудита: одна битая запись audioFiles раньше роняла весь
    // fromJson — и вся локация уходила в error-state вместо фолбэка
    // на бандл. Битые записи пропускаются, валидные парсятся.
    test('L9: битые записи audioFiles пропускаются, валидные парсятся', () {
      final e = PackPoiEntry.fromJson({
        'id': 'poi-03',
        'audioFiles': [
          {'n': 1, 'url': '/a/001.mp3'},
          {'url': '/a/002.mp3'}, // нет n
          {'n': 3}, // нет url
          {'n': '4', 'url': '/a/004.mp3'}, // n не число
          {'n': 5, 'url': ''}, // пустой url
          'не-map',
          {'n': 6, 'url': '/a/006.mp3', 'durationMs': 1500},
        ],
      });
      expect(e.audioFiles.map((f) => f.n), [1, 6]);
      expect(e.audioFiles.last.durationMs, 1500);
    });
  });

  group('LangPackLocation.fromJson', () {
    test('обязательные file/sha256; счётчики по умолчанию 0', () {
      final full = LangPackLocation.fromJson({
        'file': 'fethiye/gemiler/poi.json',
        'sha256': 'abc',
        'pois': 13,
        'sentences': 50,
        'audioFiles': 50,
      });
      expect(full.pois, 13);
      expect(full.sentences, 50);
      expect(full.audioFiles, 50);

      final min = LangPackLocation.fromJson({'file': 'f', 'sha256': 's'});
      expect(min.pois, 0);
      expect(min.sentences, 0);
      expect(min.audioFiles, 0);
    });
  });

  group('LangPackMeta.fromJson', () {
    test('карты названий парсятся', () {
      final meta = LangPackMeta.fromJson({
        'regions': {'fethiye': 'Fethiye Bay'},
        'locations': {'gemiler': 'Gemiler'},
        'trails': {'gemiler/trail-01': 'Route'},
      });
      expect(meta.regions['fethiye'], 'Fethiye Bay');
      expect(meta.locations['gemiler'], 'Gemiler');
      expect(meta.trails['gemiler/trail-01'], 'Route');
    });

    test('не-map вместо карты → пустая карта (а не краш)', () {
      final meta = LangPackMeta.fromJson({
        'regions': 'oops',
        'locations': [1, 2],
        'trails': null,
      });
      expect(meta.regions, isEmpty);
      expect(meta.locations, isEmpty);
      expect(meta.trails, isEmpty);
    });

    test('пустой JSON → все карты пустые', () {
      final meta = LangPackMeta.fromJson(const {});
      expect(meta.regions, isEmpty);
      expect(meta.locations, isEmpty);
      expect(meta.trails, isEmpty);
    });
  });

  group('LangPackManifest.fromJson', () {
    test('полный манифест', () {
      final m = LangPackManifest.fromJson({
        'format': 2,
        'locale': 'en-US',
        'digest': 'd123',
        'audioBase': '/audioguide/audio-store',
        'meta': {
          'regions': {'fethiye': 'Fethiye Bay'},
        },
        'locations': {
          'gemiler': {
            'file': 'fethiye/gemiler/poi.json',
            'sha256': 'abc',
            'pois': 13,
          },
        },
      });
      expect(m.format, 2);
      expect(m.locale, 'en-US');
      expect(m.digest, 'd123');
      expect(m.meta.regions['fethiye'], 'Fethiye Bay');
      expect(m.locations['gemiler']!.file, 'fethiye/gemiler/poi.json');
      expect(m.locations['gemiler']!.pois, 13);
    });

    test('дефолты: format 1, digest пустой, meta/locations пустые; лишние поля манифеста (audioBase) игнорируются', () {
      final m = LangPackManifest.fromJson({
        'locale': 'en-US',
        'audioBase': '/audioguide/audio-store',
      });
      expect(m.format, 1);
      expect(m.digest, '');
      expect(m.meta.regions, isEmpty);
      expect(m.locations, isEmpty);
    });

    test('locale обязателен — без него TypeError', () {
      expect(() => LangPackManifest.fromJson(const {}), throwsA(isA<TypeError>()));
    });
  });

  group('исключение', () {
    test('LangPackDigestException.toString содержит имя файла', () {
      expect(
        const LangPackDigestException('fethiye/gemiler/poi.json').toString(),
        contains('fethiye/gemiler/poi.json'),
      );
    });
  });
}
