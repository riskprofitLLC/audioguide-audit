// AU-B3 (наблюдение): sync_lang_status.py по умолчанию покрывал только en-US и
// ru-RU, а tr-TR брался через PACK_SYNC_LOCALES — полное покрытие трёх языков
// контента из коробки давал один check_pack_sync.py. Реестр формулировал это
// как «гейты сверяют все локали», поэтому дефолт обязан быть одинаковым у обоих.
//
// Страж читает оба скрипта и требует: дефолтный список локалей каждого гейта —
// ровно три языка контента, и он совпадает между скриптами. Плюс verify.sh
// обязан звать сельфтесты обоих (дефолт проверяется без сети).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Локали контента проекта: ru-RU (канон бандла), en-US и tr-TR — паки.
const kContentLocales = <String>{'ru-RU', 'en-US', 'tr-TR', 'de-DE'};

String _tool(String name) => File('../../back/db/$name').readAsStringSync();

/// Значение `DEFAULT_LOCALES = [...]` из python-скрипта.
List<String> _defaultLocales(String source) {
  final match =
      RegExp(r"DEFAULT_LOCALES\s*=\s*\[([^\]]*)\]").firstMatch(source);
  expect(match, isNotNull,
      reason: 'в скрипте нет DEFAULT_LOCALES — дефолт гейта не определить');
  final body = match!.group(1)!;
  return RegExp(r"'([^']+)'")
      .allMatches(body)
      .map((m) => m.group(1)!)
      .toList();
}

void main() {
  late final String sync;
  late final String packSync;
  late final String verify;

  setUpAll(() {
    sync = _tool('sync_lang_status.py');
    packSync = _tool('check_pack_sync.py');
    verify = File('../../back/verify.sh').readAsStringSync();
  });

  test('sync_lang_status.py по умолчанию покрывает все языки контента', () {
    expect(_defaultLocales(sync).toSet(), kContentLocales,
        reason: 'дефолт sync_lang_status потерял язык контента (AU-B3)');
  });

  test('check_pack_sync.py по умолчанию покрывает все языки контента', () {
    expect(_defaultLocales(packSync).toSet(), kContentLocales);
  });

  test('дефолты обоих гейтов не расходятся', () {
    expect(_defaultLocales(sync).toSet(), _defaultLocales(packSync).toSet(),
        reason: 'разные дефолты дают «зелёный» гейт с непроверенной локалью');
  });

  test('verify.sh зовёт сельфтесты обоих гейтов статуса', () {
    expect(verify, contains('python3 db/sync_lang_status.py --selftest'));
    expect(verify, contains('python3 db/check_pack_sync.py --selftest'));
  });
}