// O1 (аудит 7): initialBackgroundAudioLocale — стартовая локаль фоновых
// уведомлений резолвится как локаль приложения (сохранённый выбор >
// системная > ru), а не остаётся дефолтным 'ru'. В VM-тесте БД настроек
// не открыта, поэтому проверяем ветку «системная локаль».

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/services/background_audio_io.dart';


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearLocaleTestValue();
  });

  test('системная локаль en → стартовая локаль уведомлений en', () {
    TestWidgetsFlutterBinding.instance.platformDispatcher.localeTestValue =
        const Locale('en');

    expect(initialBackgroundAudioLocale(), const Locale('en'));
  });

  test('системная локаль ru → стартовая локаль уведомлений ru', () {
    TestWidgetsFlutterBinding.instance.platformDispatcher.localeTestValue =
        const Locale('ru');

    expect(initialBackgroundAudioLocale(), const Locale('ru'));
  });

  test('неподдержанная системная локаль → фолбэк на ru', () {
    TestWidgetsFlutterBinding.instance.platformDispatcher.localeTestValue =
        const Locale('fr');

    expect(initialBackgroundAudioLocale(), const Locale('ru'));
  });
}
