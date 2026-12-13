import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/admin/models/sentence_method.dart';

/// SentenceMethod.fromJson — дефолты при пустом/битом json,
/// fileName с трёхзначным номером.
void main() {
  test('полная запись', () {
    final m = SentenceMethod.fromJson({
      'island': 'fethiye',
      'poi': 'gemiler/poi-02',
      'sentence': 23,
      'voice': 'edge_marked',
    });
    expect(m.island, 'fethiye');
    expect(m.poi, 'gemiler/poi-02');
    expect(m.sentence, 23);
    expect(m.voice, 'edge_marked');
    expect(m.fileName, '023.mp3');
  });

  test('пустой json — дефолты', () {
    final m = SentenceMethod.fromJson(const {});
    expect(m.island, '');
    expect(m.poi, '');
    expect(m.sentence, 0);
    expect(m.voice, isNull);
    expect(m.fileName, '000.mp3');
  });

  test('sentence как double приводится к int', () {
    final m = SentenceMethod.fromJson({'sentence': 7.0});
    expect(m.sentence, 7);
    expect(m.fileName, '007.mp3');
  });
}
