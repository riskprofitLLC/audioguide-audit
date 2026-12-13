// Страж @-описаний ARB (AU-N2 audit-ui): у КАЖДОГО ключа каждой локали есть
// непустое описание, без заглушек-маркеров, и покрытие одинаково во всех
// трёх локалях. Зеркало гейта tool/check_arb_descriptions.py: gen-l10n
// переносит описание в doc-комментарий геттера, поэтому потерянная подсказка
// никак не роняет сборку — её ловит только гейт.
// Отрицательный контроль проверяет сам предикат на мутированных картах ARB.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _loadArb(String name) =>
    jsonDecode(File('lib/l10n/$name').readAsStringSync())
        as Map<String, dynamic>;

Set<String> _keys(Map<String, dynamic> arb) =>
    arb.keys.where((k) => !k.startsWith('@')).toSet();

String? _description(Map<String, dynamic> arb, String key) {
  final meta = arb['@$key'];
  if (meta is Map && meta['description'] is String) {
    final text = (meta['description'] as String).trim();
    return text.isEmpty ? null : text;
  }
  return null;
}

// Заглушка вместо описания: маркер миграции, пометка локали скобками, ToDo.
final _stub = RegExp(r'миграц|S5 migration|deep-audit|\(ru\)|\(en\)|\(tr\)'
    r'|TODO|FIXME');

/// Проблемы паритета описаний для карты локаль→ARB (зеркало python-гейта).
List<String> _problems(Map<String, Map<String, dynamic>> arbs) {
  final out = <String>[];
  final covered = <String, Set<String>>{};
  for (final loc in ['ru', 'en', 'tr', 'de']) {
    final arb = arbs[loc]!;
    final withDesc = <String>{};
    for (final key in _keys(arb)) {
      final text = _description(arb, key);
      if (text == null) {
        out.add('$loc/$key: нет @-описания');
        continue;
      }
      if (_stub.hasMatch(text)) {
        out.add('$loc/$key: описание-заглушка «$text»');
        continue;
      }
      withDesc.add(key);
    }
    covered[loc] = withDesc;
  }
  for (final loc in ['ru', 'en', 'tr', 'de']) {
    final lost = covered['ru']!.difference(covered[loc]!);
    if (lost.isNotEmpty) {
      out.add('$loc: без описания там, где оно есть в ru '
          '(${lost.length}): ${lost.take(10).join(', ')}');
    }
  }
  return out;
}

/// Ожидаемое число ключей в каждой локали (ru/en/tr/de).
/// Меняется только осознанно: добавил/удалил ключ в ARB — обнови
/// константу в том же коммите.
const int kExpectedArbKeyCount = 607;

void main() {
  final arbs = {
    'ru': _loadArb('app_ru.arb'),
    'en': _loadArb('app_en.arb'),
    'tr': _loadArb('app_tr.arb'),
    'de': _loadArb('app_de.arb'),
  };

  test('у каждого ключа каждой локали есть непустое @-описание', () {
    for (final loc in ['ru', 'en', 'tr', 'de']) {
      for (final key in _keys(arbs[loc]!)) {
        expect(_description(arbs[loc]!, key), isNotNull,
            reason: '$loc/$key: подсказка переводчику потеряна');
      }
    }
  });

  test('описаний столько же, сколько ключей — во всех трёх локалях', () {
    for (final loc in ['ru', 'en', 'tr', 'de']) {
      expect(_keys(arbs[loc]!).length, kExpectedArbKeyCount, reason: '$loc: сменился набор ключей');
      int withDesc = 0;
      for (final key in _keys(arbs[loc]!)) {
        if (_description(arbs[loc]!, key) != null) withDesc++;
      }
      expect(withDesc, _keys(arbs[loc]!).length,
            reason: '$loc: покрытие описаний неполное');
    }
  });

  test('среди описаний нет заглушек-маркеров', () {
    for (final loc in ['ru', 'en', 'tr', 'de']) {
      for (final key in _keys(arbs[loc]!)) {
        final text = _description(arbs[loc]!, key);
        expect(text == null || !_stub.hasMatch(text), isTrue,
            reason: '$loc/$key: описание-заглушка «$text»');
      }
    }
  });

  test('покрытие описаний одинаково во всех локалях', () {
    expect(_problems(arbs), isEmpty);
  });

  test('отрицательный контроль: потерянное описание и заглушка находятся',
      () {
    Map<String, Map<String, dynamic>> copy() =>
        arbs.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v)));

    // Описание удалено у одного ключа en — гейт обязан это увидеть.
    final dropped = copy();
    dropped['en']!.remove('@navHome');
    expect(_problems(dropped), isNotEmpty);

    // Описание заменено заглушкой в ru — тоже проблема.
    final stubbed = copy();
    stubbed['ru']!['@navHome'] = {'description': 'Добавлено миграцией S5'};
    expect(_problems(stubbed), isNotEmpty);

    // Описание осталось только в ru — паритет покрытия нарушен.
    final onlyRu = copy();
    onlyRu['tr']!.remove('@navHome');
    onlyRu['en']!.remove('@navHome');
    expect(_problems(onlyRu), isNotEmpty);
  });

  test('verify.sh гоняет гейт описаний и его сельфтест', () {
    final verify = File('tool/verify.sh').readAsStringSync();
    expect(verify.contains('check_arb_descriptions.py --selftest'), isTrue,
        reason: 'сельфтест гейта @-описаний не вызван из verify.sh');
    expect(verify.contains('check_arb_descriptions.py'), isTrue,
        reason: 'гейт @-описаний не вызван из verify.sh');
  });
}