import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/audio/services/background_audio.dart';

// Регрессия bab9ac74: app.dart присваивал backgroundAudioLocale через
// barrel-импорт background_audio.dart, но символ жил только в io-импле —
// web-сборка падала с «setter isn't defined». Этот тест фиксирует, что
// локаль уведомлений — часть ОБЩЕГО API barrel-экспорта. Web-сторону
// покрывает сборка в tool/verify.sh (flutter build web --debug).
void main() {
  test('общий API фонового аудио содержит держатель локали', () {
    final before = backgroundAudioLocale;
    backgroundAudioLocale = const Locale('en');
    expect(backgroundAudioLocale, const Locale('en'));
    backgroundAudioLocale = before;
    expect(backgroundAudioLocale, before);
  });

  // N5: титул трека для медиа-уведомления — тоже часть общего API
  // barrel-экспорта (web-вариант держит no-op заглушку, иначе web-сборка
  // упадёт с «setter isn't defined», как было с локалью в N1).
  test('общий API фонового аудио содержит держатель титула трека', () {
    final before = backgroundAudioTrackTitle;
    backgroundAudioTrackTitle = 'Cape Kumburnu';
    expect(backgroundAudioTrackTitle, 'Cape Kumburnu');
    backgroundAudioTrackTitle = before;
    expect(backgroundAudioTrackTitle, before);
  });

  // L8: резолвер титула трека — тоже часть общего API barrel-экспорта
  // (web-вариант держит заглушку, иначе web-сборка упадёт с
  // «setter isn't defined», как было с локалью в N1).
  test('общий API фонового аудио содержит резолвер титула трека', () async {
    final before = trackTitleResolver;
    trackTitleResolver = (file) async => 'Resolved: $file';
    expect(await trackTitleResolver!('x.mp3'), 'Resolved: x.mp3');
    trackTitleResolver = before;
    expect(trackTitleResolver, before);
  });
}
