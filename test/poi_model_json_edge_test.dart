import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/poi/models/poi.dart';

/// Граничные случаи разбора poi.json и производных полей модели:
/// обязательные поля, длительности предложений, audioFileUrls/DurationsMs.
void main() {
  Map<String, dynamic> baseJson() => {
    'id': 'poi-01',
    'title': 'Точка',
    'latitude': 36.6,
    'longitude': 29.1,
  };

  group('Poi.fromJson — обязательные поля', () {
    test('нет id — FormatException', () {
      final json = baseJson()..remove('id');
      expect(() => Poi.fromJson(json), throwsA(isA<FormatException>()));
    });

    test('пустой id — FormatException', () {
      expect(
        () => Poi.fromJson(baseJson()..['id'] = ''),
        throwsA(isA<FormatException>()),
      );
    });

    test('title в файле игнорируется — название только из БД', () {
      // Единственный источник заголовков — content_meta.title: парсер
      // поле `title` из poi.json не читает, поэтому его отсутствие (и
      // присутствие) дают одно и то же — null в модели.
      final withoutTitle = Poi.fromJson(baseJson()..remove('title'));
      final withTitle = Poi.fromJson(
        baseJson()..['title'] = 'Дубль из бандла',
      );
      expect(withoutTitle.title, isNull);
      expect(withTitle.title, isNull);
    });

    test('нет координат — FormatException', () {
      expect(
        () => Poi.fromJson(baseJson()..remove('latitude')),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => Poi.fromJson(baseJson()..remove('longitude')),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Poi.sentenceDurations', () {
    test('null когда нет audioFileUrls', () {
      final poi = Poi.fromJson(baseJson());
      expect(poi.sentenceDurations('gemiler'), isNull);
    });

    test('null когда audioFileUrls пустой', () {
      final poi = Poi.fromJson(baseJson()..['audioFileUrls'] = <String>[]);
      expect(poi.sentenceDurations('gemiler'), isNull);
    });

    test('null когда нет audioFileDurationsMs', () {
      final poi = Poi.fromJson(
        baseJson()..['audioFileUrls'] = ['a.mp3', 'b.mp3'],
      );
      expect(poi.sentenceDurations('gemiler'), isNull);
    });

    test('элементы: положительная длительность → Duration, иначе null', () {
      final poi = Poi.fromJson(
        baseJson()
          ..['audioFileUrls'] = ['a.mp3', 'b.mp3', 'c.mp3']
          ..['audioFileDurationsMs'] = [1500, 0, 250],
      );
      final durs = poi.sentenceDurations('gemiler');
      expect(durs, isNotNull);
      expect(durs!.length, 3);
      expect(durs[0], const Duration(milliseconds: 1500));
      expect(durs[1], isNull, reason: 'нулевая длительность — неизвестна');
      expect(durs[2], const Duration(milliseconds: 250));
    });

    test('короткий список длительностей — хвост null', () {
      final poi = Poi.fromJson(
        baseJson()
          ..['audioFileUrls'] = ['a.mp3', 'b.mp3']
          ..['audioFileDurationsMs'] = [900],
      );
      final durs = poi.sentenceDurations('gemiler')!;
      expect(durs[0], const Duration(milliseconds: 900));
      expect(durs[1], isNull);
    });
  });

  group('Poi.fromJson — списки audioFileUrls/audioFileDurationsMs', () {
    test('audioFileUrls приводятся к строкам', () {
      final poi = Poi.fromJson(
        baseJson()..['audioFileUrls'] = ['a.mp3', 42],
      );
      expect(poi.audioFileUrls, ['a.mp3', '42']);
    });

    test('audioFileDurationsMs приводятся к int через num', () {
      final poi = Poi.fromJson(
        baseJson()..['audioFileDurationsMs'] = [1500, 2500.0],
      );
      expect(poi.audioFileDurationsMs, [1500, 2500]);
    });
  });
}
