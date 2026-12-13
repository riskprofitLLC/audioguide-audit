// Страж l10n: (1) en/ru/tr ARB имеют одинаковый набор ключей;
// (2) КАЖДЫЙ ключ имеет потребителя в lib/ (l10n.<key> / appL10n(context).<key>).
// Мёртвые ключи — повод либо вернуть потребителя, либо удалить ключ
// (4 таких удалены 29.11.2026: adminAudioNoVoice, langSwitcherSemantics,
// listenAudioGuide, showOnMap).
// C3 audit-ui: турецкая локаль в паритете ОБЯЗАТЕЛЬНА — шаблон локалей
// русский (l10n.yaml), поэтому ключ, потерянный в tr, gen-l10n не роняет,
// а молча отдаёт русское значение («tr»: 1 untranslated message(s), exit 0).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _loadArb(String name) =>
    jsonDecode(File('lib/l10n/$name').readAsStringSync())
        as Map<String, dynamic>;

Set<String> _keys(Map<String, dynamic> arb) =>
    arb.keys.where((k) => !k.startsWith('@')).toSet();

String _libSources() {
  final buf = StringBuffer();
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    // сгенерированные файлы — сами потребители по определению, пропускаем
    if (f.path.contains('l10n/app_localizations')) continue;
    buf.write(f.readAsStringSync());
  }
  return buf.toString();
}

void main() {
  final en = _keys(_loadArb('app_en.arb'));
  final ru = _keys(_loadArb('app_ru.arb'));
  final tr = _keys(_loadArb('app_tr.arb'));

  test('en и ru ARB имеют одинаковые ключи', () {
    expect(en.difference(ru), isEmpty, reason: 'ключи только в en');
    expect(ru.difference(en), isEmpty, reason: 'ключи только в ru');
  });

  test('ru, en и tr ARB имеют одинаковые ключи', () {
    expect(tr.difference(ru), isEmpty, reason: 'ключи только в tr');
    expect(ru.difference(tr), isEmpty, reason: 'ключи только в ru');
    expect(en.difference(ru), isEmpty, reason: 'ключи только в en');
    expect(ru.difference(en), isEmpty, reason: 'ключи только в ru');
  });

  test('три локали несут равное число ключей', () {
    expect(tr.length, ru.length);
    expect(en.length, ru.length);
  });

  test('плейсхолдеры простых сообщений совпадают во всех локалях', () {
    final arbs = {
      'en': _loadArb('app_en.arb'),
      'ru': _loadArb('app_ru.arb'),
      'tr': _loadArb('app_tr.arb'),
      'de': _loadArb('app_de.arb'),
    };
    // ICU-plural сверяет гейт tool/check_l10n_parity.py (ветки категорий у
    // локалей свои); здесь — только сообщения без plural/select.
    final simple = <String>[];
    for (final k in ru) {
      final src = arbs['ru']![k] as String;
      if (src.contains(', plural,') || src.contains(', select,')) continue;
      simple.add(k);
    }
    final ph = RegExp(r'\{[a-zA-Z_][a-zA-Z0-9_]*\}');
    for (final k in simple) {
      final want = ph.allMatches(arbs['ru']![k] as String).map((m) => m[0]).toSet();
      for (final loc in ['en', 'tr', 'de']) {
        final got = ph
            .allMatches(arbs[loc]![k] as String)
            .map((m) => m[0])
            .toSet();
        expect(got, want, reason: '$loc/$k: плейсхолдеры разошлись');
      }
    }
  });

  test('каждый ARB-ключ имеет потребителя в lib/', () {
    final src = _libSources();
    final missing = <String>[
      for (final k in en)
        if (!RegExp(r'\.\s*' + RegExp.escape(k) + r'\b').hasMatch(src)) k,
    ];
    expect(missing, isEmpty, reason: 'ключи без потребителя: $missing');
  });
}
