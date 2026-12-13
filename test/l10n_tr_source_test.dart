// C2/V1 audit-ui: турецкая локаль UI регенерируема из РЕПОЗИТОРНОГО источника.
//
// app_tr.arb — сгенерированный артефакт (tool/build_tr_arb.py). Пока исходники
// переводов лежали в игнорируемом tmp/, файл нельзя было ни пересобрать, ни
// починить штатным конвейером: источник теперь в tool/l10n_src/tr/*.json.
// Страж держит связь «источник → ARB» и эндонимы названий языков.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _loadArb(String name) =>
    jsonDecode(File('lib/l10n/$name').readAsStringSync())
        as Map<String, dynamic>;

Set<String> _keys(Map<String, dynamic> arb) =>
    arb.keys.where((k) => !k.startsWith('@')).toSet();

/// Источник переводов tr: все *.json каталога склеиваются (чанковая раздача
/// перевода поддержана сборщиком).
Map<String, dynamic> _loadSource() {
  final dir = Directory('tool/l10n_src/tr');
  final out = <String, dynamic>{};
  for (final f in dir.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.json')).toList()
    ..sort((a, b) => a.path.compareTo(b.path))) {
    final data = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    data.forEach((k, v) => out[k] = v);
  }
  return out;
}

/// Имя переменной ICU-plural шаблона (`{count, plural, …}`) или null.
final RegExp _pluralVar = RegExp(r'\{\s*([a-zA-Z_][a-zA-Z0-9_]*)\s*,\s*plural');

void main() {
  late final Map<String, dynamic> ru;
  late final Map<String, dynamic> trArb;
  late final Map<String, dynamic> src;
  late final Set<String> ruKeys;
  late final Set<String> trKeys;

  setUpAll(() {
    ru = _loadArb('app_ru.arb');
    trArb = _loadArb('app_tr.arb');
    src = _loadSource();
    ruKeys = _keys(ru);
    trKeys = _keys(trArb);
  });

  test('каталог источника переводов tr есть в репозитории', () {
    expect(Directory('tool/l10n_src/tr').existsSync(), isTrue,
        reason: 'источник переводов tr должен лежать в репозитории, не в tmp/');
    expect(src, isNotEmpty);
  });

  test('источник переводов покрывает все ключи шаблона и не несёт лишних', () {
    expect(src.keys.where((k) => !ruKeys.contains(k)).toList(), isEmpty,
        reason: 'ключи источника, отсутствующие в шаблоне app_ru.arb');
    expect(ruKeys.where((k) => !src.containsKey(k)).toList(), isEmpty,
        reason: 'ключи шаблона без турецкого перевода');
    expect(src.length, ruKeys.length);
  });

  test('в источнике нет пустых переводов', () {
    final empty = src.entries
        .where((e) => (e.value is! String) || (e.value as String).trim().isEmpty)
        .map((e) => e.key)
        .toList();
    expect(empty, isEmpty);
  });

  // V1 audit-ui: эндонимы — язык называется сам собой в любой локали.
  test('источник несёт эндонимы названий языков', () {
    expect(src['languageRu'], 'Русский');
    expect(src['languageEn'], 'English');
    expect(src['languageTr'], 'Türkçe');
  });

  test('ARB tr собирается из источника побайтово (plural-обёртка)', () {
    // Зеркало tool/build_tr_arb.py: у турецкого единственная категория plural,
    // поэтому простой перевод оборачивается в `{var, plural, other{…}}`.
    String expected(String key) {
      final value = (src[key] as String).trim();
      final m = _pluralVar.firstMatch(ru[key] as String);
      return m == null ? value : '{${m.group(1)}, plural, other{$value}}';
    }

    for (final k in trKeys) {
      expect(trArb[k], expected(k), reason: '$k: ARB разошёлся с источником');
    }
  });

  test('verify.sh гоняет оба гейта турецкой локали', () {
    final verify = File('tool/verify.sh').readAsStringSync();
    expect(verify.contains('check_l10n_parity.py'), isTrue,
        reason: 'гейт паритета UI-локалей не вызван из verify.sh');
    expect(verify.contains('build_tr_arb.py --check'), isTrue,
        reason: 'проверка сборки tr ARB не вызвана из verify.sh');
  });
}
