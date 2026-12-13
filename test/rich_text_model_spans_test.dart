import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/admin/services/rich_text_model.dart';

/// Методы RichSpan (shifted/clipped/covers) и сериализация незакрытых
/// маркеров — в rich_text_model_test этих веток нет.
void main() {
  RichSpan span({int start = 2, int end = 5, bool bold = false, bool italic = false, bool red = false, bool blue = false}) =>
      RichSpan(start, end, bold: bold, italic: italic, red: red, blue: blue);

  group('RichSpan.shifted', () {
    test('сдвигает обе границы и хранит все флаги', () {
      final s = span(start: 2, end: 5, bold: true, red: true).shifted(10);
      expect(s.start, 12);
      expect(s.end, 15);
      expect(s.bold, isTrue);
      expect(s.red, isTrue);
    });

    test('отрицательный сдвиг', () {
      final s = span(start: 10, end: 12).shifted(-4);
      expect(s.start, 6);
      expect(s.end, 8);
    });
  });

  group('RichSpan.clipped', () {
    test('обрезает обе границы в окно', () {
      final s = span(start: 0, end: 20).clipped(5, 10);
      expect(s.start, 5);
      expect(s.end, 10);
    });

    test('границы внутри окна не двигаются', () {
      final s = span(start: 6, end: 8).clipped(5, 10);
      expect(s.start, 6);
      expect(s.end, 8);
    });
  });

  group('RichSpan.covers', () {
    test('диапазон внутри — true', () {
      expect(span(start: 2, end: 10).covers(4, 6), isTrue);
    });

    test('границы совпадают — true', () {
      expect(span(start: 2, end: 10).covers(2, 10), isTrue);
    });

    test('выходит за границу — false', () {
      expect(span(start: 2, end: 10).covers(1, 6), isFalse);
      expect(span(start: 2, end: 10).covers(4, 11), isFalse);
    });
  });

  group('serializeRich — незакрытые маркеры восстанавливаются буквально', () {
    test('незакрытый красный жирный → ==**', () {
      final doc = parseRich('текст ==**незакрыто');
      expect(serializeRich(doc.plain, doc.spans), contains('==**'));
    });

    test('незакрытый синий → ++**', () {
      final doc = parseRich('текст ++**незакрыто');
      expect(serializeRich(doc.plain, doc.spans), contains(kBlueOpen));
    });

    test('незакрытый bold+italic → ***', () {
      final doc = parseRich('текст ***незакрыто');
      expect(serializeRich(doc.plain, doc.spans), contains('***'));
    });

    test('незакрытый bold → **', () {
      final doc = parseRich('текст **незакрыто');
      final out = serializeRich(doc.plain, doc.spans);
      expect(out, contains('**'));
      expect(out, isNot(contains('***')));
    });

    test('roundtrip закрытых маркеров не теряет текст', () {
      const raw = 'раз **жирный** и ==**красный**== конец';
      final doc = parseRich(raw);
      expect(serializeRich(doc.plain, doc.spans), raw);
    });
  });
}
