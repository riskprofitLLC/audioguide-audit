// FIX-ALL(ANALYZE-PATH): гейт анализа обязан работать на любом пути воркспейса.
//
// flutter analyze поднимает analysis server в LSP-режиме, и на не-ASCII пути
// (кириллический worktree) сервер умирает на разборе initialize-сообщения —
// «Unterminated string», код 255. Ступень verify.sh молча считалась проваленной,
// хотя код чист. Эти тесты стерегут саму ступень: фолбэк на dart analyze нельзя
// снять, не сломав гейт, а пути разбора — заменить на пустые.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String step;

  setUpAll(() {
    final verify = File('tool/verify.sh').readAsStringSync();
    // Ступень анализа — от её заголовка до следующей ступени.
    final start = verify.indexOf('step "flutter analyze"');
    final end = verify.indexOf('step "flutter test"');
    expect(start, greaterThan(-1), reason: 'в verify.sh нет ступени flutter analyze');
    expect(end, greaterThan(start), reason: 'ступень test должна идти после analyze');
    step = verify.substring(start, end);
  });

  test('ступень зовёт flutter analyze со нефатальными warning/info', () {
    expect(step, contains('flutter analyze --no-pub'));
    expect(step, contains('--no-fatal-warnings'));
    expect(step, contains('--no-fatal-infos'));
  });

  test('отказ flutter перезапускается через dart analyze', () {
    // Якорь — сама команда, а не упоминание в комментарии.
    const call = 'run "analyze" dart analyze --no-fatal-warnings lib test';
    expect(step, contains(call), reason: 'фолбэк обязан разбирать lib и test явными путями');
    // Фолбэк — именно ПОСЛЕ flutter, иначе это не фолбэк.
    expect(
      step.indexOf(call),
      greaterThan(step.indexOf('flutter analyze --no-pub')),
    );
  });

  test('фолбэк считается ступенью гейта, а не молчаливым продолжением', () {
    expect(
      step,
      contains('run "analyze" dart analyze'),
      reason: 'без run падение фолбэка не посчитается провалом ступени',
    );
  });

  test('dart analyze не получает неподдержанный --no-fatal-infos', () {
    // dart analyze такого флага не имеет: «Cannot negate option», гейт вышел бы
    // из строя при первом же падении flutter.
    final fallback = step.substring(step.indexOf('run "analyze" dart analyze'));
    expect(fallback.contains('--no-fatal-infos'), isFalse);
  });
}