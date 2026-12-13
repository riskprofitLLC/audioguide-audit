// TASK D: контракт деплой-сборки — define'ы нельзя потерять.
//
// Прод ушёл без --dart-define (обёртка nohup теряла аргументы): читатель
// считал БД недоступной и молча работал по бандлу ru-RU. Эти тесты стерегут
// саму команду сборки: новый обязательный define нельзя добавить в код,
// забыв про tool/build_deploy_web.sh, а гейт verify.sh — не снять.


import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/repo_file.dart';

/// Define'ы, без которых деплой-бандл неработоспособен (TASK D).
const kRequiredDeployDefines = <String>[
  'ADMIN_ENABLED',
  'ADMIN_PROXY_URL',
  'DB_CONTENT_URL',
];

final _fromEnvironmentPattern =
    RegExp(r'''(String|bool)\.fromEnvironment\(\s*''');

void main() {
  final script = readRepoFile('tool/build_deploy_web.sh');
  final checker = readRepoFile('tool/check_bundle_defines.sh');
  final verify = readRepoFile('tool/verify.sh');

  test('скрипт деплой-сборки перечисляет все обязательные define\'ы', () {
    for (final name in kRequiredDeployDefines) {
      expect(
        script,
        contains('--dart-define=$name='),
        reason: 'define $name обязан быть явно в tool/build_deploy_web.sh',
      );
    }
  });

  test('скрипт собирает release с --no-pub и базовым путём деплоя', () {
    expect(script, contains('flutter build web --release --no-pub'));
    expect(script, contains('--no-web-resources-cdn'));
    expect(script, contains(r'--base-href="$DEPLOY_BASE_PATH/"'));
  });

  test('скрипт проверяет define\'ы в готовом бандле и падает при потере', () {
    expect(script, contains('tool/check_bundle_defines.sh build/web'));
    expect(script, contains('НЕ ПРИГОДНА ДЛЯ ДЕПЛОЯ'));
  });

  test('чекер бандла знает каждый обязательный define', () {
    for (final name in kRequiredDeployDefines) {
      expect(checker, contains(name), reason: 'чекер должен ловить потерю $name');
    }
    // Имена define'ов в бандле не ищем — там только значения.
    expect(checker, contains('инлайнит'));
  });

  test('код читает каждый обязательный define через fromEnvironment', () {
    final sources = repoDir('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final name in kRequiredDeployDefines) {
      final found = sources.any((file) =>
          _fromEnvironmentPattern.hasMatch(file.readAsStringSync()) &&
          file.readAsStringSync().contains("'$name'"));
      expect(found, isTrue, reason: 'в lib/ нет чтения define $name');
    }
  });

  test('verify.sh гоняет сельфтест деплой-define\'ов', () {
    expect(verify, contains('build_deploy_web.sh --selftest'));
  });
}
