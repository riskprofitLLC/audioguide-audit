// Ссылки на фото из БД (таблица poi_images): разбор ответа прокси,
// кеш устройства и применение к списку точек. Поле images в poi.json
// удалено — БД единственный источник списка кадров.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/content/services/db_content_service.dart';
import 'package:island_guide/features/content/services/lang_pack_storage_base.dart';
import 'package:island_guide/features/poi/models/poi.dart';

class _FakeHttp implements DbContentHttpClient {
  _FakeHttp(this.body);

  final String body;

  @override
  Future<String> get(Uri url) async => body;
}

class _BrokenHttp implements DbContentHttpClient {
  @override
  Future<String> get(Uri url) async => throw Exception('нет сети');
}

class _FakeStorage implements LangPackStorage {
  final Map<String, Map<String, List<int>>> data = {};

  @override
  Future<Uint8List?> read(String locale, String relPath) async =>
      data[locale]?[relPath] == null
          ? null
          : Uint8List.fromList(data[locale]![relPath]!);

  @override
  Future<void> write(String locale, String relPath, Uint8List bytes) async {
    data.putIfAbsent(locale, () => {})[relPath] = bytes;
  }

  @override
  Future<void> clear(String locale) async {
    data.remove(locale);
  }
}

const _payload = '''
{
  "island": "gemiler",
  "lang": "ru-RU",
  "sentences": [],
  "meta": [],
  "stress": [],
  "images": [
    {"island":"gemiler","poi":"poi-01","n":1,"path":"way/poi-01/poi-01-1.jpg"},
    {"island":"gemiler","poi":"poi-01","n":2,"path":"way/poi-01/poi-01-2.jpg"},
    {"island":"gemiler","poi":"poi-01","n":10,"path":"way/poi-01/poi-01-10.jpg"},
    {"island":"gemiler","poi":"poi-02","n":1,"path":"way/poi-02/poi-02-1.jpg"}
  ]
}
''';

void main() {
  group('parseDbLocationJson — фото точки', () {
    test('кадры группируются по точке и выстраиваются по номеру', () {
      final content = parseDbLocationJson(_payload, fallbackLang: 'ru-RU')!;

      expect(content.images.keys, unorderedEquals(['poi-01', 'poi-02']));
      expect(content.imagesOf('poi-01'), [
        'way/poi-01/poi-01-1.jpg',
        'way/poi-01/poi-01-2.jpg',
        'way/poi-01/poi-01-10.jpg',
      ]);
      expect(content.imagesOf('poi-02'), ['way/poi-02/poi-02-1.jpg']);
      // Точки без ссылок в БД — пустой список, а не null.
      expect(content.imagesOf('poi-99'), isEmpty);
    });

    test('порядок задаёт номер кадра, а не имя файла', () {
      // Ответ пришл в произвольном порядке («…-10» перед «…-2») —
      // галерея обязана показать съёмку по порядку.
      const shuffled = '''
{"island":"gemiler","lang":"ru-RU","sentences":[],"meta":[],
 "images":[
   {"island":"gemiler","poi":"poi-05","n":10,"path":"no-way/poi-05/poi-05-10.jpg"},
   {"island":"gemiler","poi":"poi-05","n":2,"path":"no-way/poi-05/poi-05-2.jpg"}
 ]}
''';
      final content = parseDbLocationJson(shuffled, fallbackLang: 'ru-RU')!;

      expect(content.imagesOf('poi-05'), [
        'no-way/poi-05/poi-05-2.jpg',
        'no-way/poi-05/poi-05-10.jpg',
      ]);
    });

    test('битые строки фото локацию не роняют', () {
      const broken = '''
{"island":"gemiler","lang":"ru-RU","sentences":[{"sentence":1}],"meta":[{}],
 "images":[{"nope":1},{"path":"a.jpg"},{"poi":"poi-07"},{"poi":"poi-08","n":0,"path":"b.jpg"}]}
''';
      final content = parseDbLocationJson(broken, fallbackLang: 'ru-RU')!;

      expect(content.sentences, isEmpty);
      expect(content.texts, isEmpty);
      expect(content.images, isEmpty);
    });

    test('локация только с фото не считается пустой', () {
      final content = parseDbLocationJson(_payload, fallbackLang: 'ru-RU')!;

      expect(content.isEmpty, isFalse);
    });
  });

  group('applyDbContentToPois — фото из БД', () {
    test('ссылки берутся из БД и сохраняют порядок кадров', () {
      final content = parseDbLocationJson(_payload, fallbackLang: 'ru-RU')!;

      final pois = applyDbContentToPois([
        const Poi(
          id: 'poi-01',
          title: 'Вход на остров Гемилер',
          latitude: 36.55,
          longitude: 29.08,
        ),
        const Poi(
          id: 'not-in-db',
          title: 'Нет в БД',
          latitude: 36.5,
          longitude: 29.0,
        ),
      ], content);

      expect(pois.first.imagePaths, [
        'way/poi-01/poi-01-1.jpg',
        'way/poi-01/poi-01-2.jpg',
        'way/poi-01/poi-01-10.jpg',
      ]);
      // Точка без записи в БД не тронута.
      expect(pois.last.title, 'Нет в БД');
    });

    test('точка без ссылок в БД остаётся с бундловым списком', () {
      const payload = '''
{"island":"gemiler","lang":"ru-RU","sentences":[],"meta":[],
 "images":[{"island":"gemiler","poi":"poi-02","n":1,"path":"way/photo-not-used"}]}
''';
      final content = parseDbLocationJson(payload, fallbackLang: 'ru-RU')!;

      final pois = applyDbContentToPois([
        const Poi(
          id: 'no-photos',
          title: 'Без фото в БД',
          latitude: 36.5,
          longitude: 29.0,
        ),
      ], content);

      expect(pois.single.imagePaths, isEmpty);
    });
  });

  group('DbContentService — фото в кеше устройства', () {
    test('офлайн галереи строятся по ранее скачанным ссылкам', () async {
      final storage = _FakeStorage();
      final online = DbContentService(
        httpClient: _FakeHttp(_payload),
        storage: storage,
        baseUrl: 'https://example.invalid/content',
      );

      final fresh = await online.load('gemiler', 'ru-RU');
      expect(fresh!.imagesOf('poi-01'), hasLength(3));
      expect(storage.data['db-ru-RU']!.containsKey('gemiler.json'), isTrue);

      // Сеть умерла — читаем кеш: ссылки на фото едут вместе с контентом.
      final offline = DbContentService(
        httpClient: _BrokenHttp(),
        storage: storage,
        baseUrl: 'https://example.invalid/content',
      );
      final cached = await offline.load('gemiler', 'ru-RU');

      expect(cached!.imagesOf('poi-01'), [
        'way/poi-01/poi-01-1.jpg',
        'way/poi-01/poi-01-2.jpg',
        'way/poi-01/poi-01-10.jpg',
      ]);
    });
  });
}
