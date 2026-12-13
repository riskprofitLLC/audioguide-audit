// Страж TASK AUDIO-MANIFEST-NO-TEXTS: манифесты озвучки
// (content/<регион>/<локация>/audio/<way>/poi-NN/manifest.json) не несут
// текстов предложений. Правило владельца (30.11.2026): тексты живут ТОЛЬКО
// в БД (`sentence_content.text`), метки ударений генерируются из
// `stress_places` на лету — в бандле их нет вовсе.
//
// Манифест остаётся служебным: номер предложения, файл, абзац, признак
// последнего в абзаце, краевые слова для сверки ASR и длительность.
// Приложение в рантайме читает из него только first_word/last_word
// (`parseSentencesManifest`), поэтому снятие текста на работу читателя
// не влияет — это и проверяет второй тест.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/admin/presentation/widgets/admin_audio_panel.dart';

// Поля-дубли текста: их в манифесте быть не должно.
const _textFields = <String>['text', 'marked'];

// Служебные поля предложения: без них манифест бесполезен.
const _requiredFields = <String>[
  'n',
  'file',
  'paragraph',
  'last_in_paragraph',
  'first_word',
  'last_word',
  'duration_ms',
];

// Пороги покрытия: ниже — страж ослеп и проверяет пустоту.
const _minManifests = 200;
const _minSentences = 4000;

List<File> _manifests() {
  final root = Directory('content');

  if (!root.existsSync()) return const [];

  return root
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) =>
          f.path.replaceAll(r'\', '/').contains('/audio/') &&
          f.path.split('/').last == 'manifest.json')
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

void main() {
  group('манифесты озвучки без текстов', () {
    test('ни один manifest.json под content/**/audio/** не несёт text', () {
      final manifests = _manifests();
      expect(manifests.length, greaterThanOrEqualTo(_minManifests));

      var sentences = 0;
      final offenders = <String>[];

      for (final file in manifests) {
        final data =
            jsonDecode(file.readAsStringSync(encoding: utf8)) as Map<String, dynamic>;

        for (final key in const ['poi', 'island', 'region', 'sentences']) {
          expect(data.containsKey(key), isTrue, reason: '${file.path}: нет $key');
        }

        // Название точки живёт только в БД (content_meta.title) — в манифесте
        // его быть не должно (дубль текста вне БД).
        expect(data.containsKey('title'), isFalse,
            reason: '${file.path}: манифест несёт title — дубль content_meta.title');

        for (final entry in data['sentences'] as List<dynamic>) {
          sentences++;

          final sentence = entry as Map<String, dynamic>;

          for (final field in _requiredFields) {
            expect(sentence.containsKey(field), isTrue,
                reason: '${file.path}: у предложения нет $field');
          }

          for (final field in _textFields) {
            if (sentence.containsKey(field)) {
              offenders.add('${file.path}: предложение ${sentence['n']} несёт $field');
            }
          }
        }
      }

      expect(sentences, greaterThanOrEqualTo(_minSentences));
      expect(offenders, isEmpty,
          reason: 'тексты предложений живут в sentence_content БД, '
              'не в манифестах бандла');
    });

    test('рантайм приложения читает из манифеста только краевые слова', () {
      // Манифест со служебными полями разбирается; текст даже если бы
      // остался в файле — приложению не нужен (парсер берёт first/last word).
      final meta = parseSentencesManifest(jsonEncode({
        'poi': 'poi-01',
        'sentences': [
          {
            'n': 1,
            'file': '001.mp3',
            'text': 'Лишний текст, которого здесь быть не должно.',
            'paragraph': 1,
            'last_in_paragraph': false,
            'first_word': 'стоите',
            'last_word': 'эпохе',
            'duration_ms': 7560,
          },
        ],
      }));

      expect(meta.keys, ['001.mp3']);
      expect(meta['001.mp3']!.firstWord, 'стоите');
      expect(meta['001.mp3']!.lastWord, 'эпохе');
    });
  });
}