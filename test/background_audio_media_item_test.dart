// N5 (аудит #2): метаданные MediaItem у источников фонового аудио —
// artist локализуется через ARB (а не хардкод-русской строкой), а
// title берётся из backgroundAudioTrackTitle (локализованный титул
// точки), фолбэк — имя файла (titleFromAssetPath).

import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'package:island_guide/features/audio/services/background_audio_io.dart';

late Directory tempRoot;

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempRoot = await Directory.systemTemp.createTemp('bg_media_item_test');
    addTearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    // cachedRemoteAudioSource пишет в pack-кеш (io) — мок path_provider.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return tempRoot.path;
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    backgroundAudioLocale = const Locale('ru');
    backgroundAudioTrackTitle = null;
    trackTitleResolver = null;
  });

  test('artist локализован: en → «Island Guide audio guide», ru → «Аудиогид Island Guide»', () async {
    backgroundAudioLocale = const Locale('en');

    final enSource = await assetAudioSource('assets/content/fethiye/gemiler/audio/way/01 - Entrance.mp3');
    final enTag = (enSource as UriAudioSource).tag as MediaItem;
    expect(enTag.artist, 'Island Guide audio guide');

    backgroundAudioLocale = const Locale('ru');

    final ruSource = await assetAudioSource('assets/content/fethiye/gemiler/audio/way/01 - Entrance.mp3');
    final ruTag = (ruSource as UriAudioSource).tag as MediaItem;
    expect(ruTag.artist, 'Аудиогид Island Guide');
  });

  test('хардкод-русского artist в источнике из кеша пака убран (N5)', () async {
    backgroundAudioLocale = const Locale('en');

    final source = await cachedRemoteAudioSource(
      'https://app.test/audioguide/audio-store/en-US/fethiye/bay/no-way/poi-19/032.mp3',
      Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00]),
    );

    final tag = (source as UriAudioSource).tag as MediaItem;
    expect(tag.artist, 'Island Guide audio guide');
    // Без титула трека — фолбэк на имя файла.
    expect(tag.title, '032');
  });

  test('title: локализованный титул точки перекрывает имя файла', () async {
    backgroundAudioTrackTitle = 'Cape Kumburnu';

    final asset = await assetAudioSource('assets/content/fethiye/bay/audio/no-way/19 - Kumburnu Beach.mp3');
    expect(((asset as UriAudioSource).tag as MediaItem).title, 'Cape Kumburnu');

    final cached = await cachedRemoteAudioSource(
      'https://app.test/audioguide/audio-store/en-US/fethiye/bay/no-way/poi-19/007.mp3',
      Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00]),
    );
    expect(((cached as UriAudioSource).tag as MediaItem).title, 'Cape Kumburnu');

    // Сброшен титул — снова имя файла.
    backgroundAudioTrackTitle = null;

    final fallback = await assetAudioSource('assets/content/fethiye/bay/audio/no-way/19 - Kumburnu Beach.mp3');
    expect(((fallback as UriAudioSource).tag as MediaItem).title, 'Kumburnu Beach');
  });

  test('L8: источник ждёт асинхронный резолвер титула до создания MediaItem', () async {
    // Резолвер «долгий» (холодный poisFamily): титул обязан попасть в тег
    // первого эмишена, а не имя файла.
    trackTitleResolver = (file) async {
      // Асинхронный резолвер без реальной задержки: важен сам факт
      // ожидания, а не длительность.
      await Future<void>.value();
      return 'Cape Kumburnu (resolved)';
    };

    final asset = await assetAudioSource('assets/content/fethiye/bay/audio/no-way/19 - Kumburnu Beach.mp3');
    expect(((asset as UriAudioSource).tag as MediaItem).title, 'Cape Kumburnu (resolved)');

    final cached = await cachedRemoteAudioSource(
      'https://app.test/audioguide/audio-store/en-US/fethiye/bay/no-way/poi-19/007.mp3',
      Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00]),
    );
    expect(((cached as UriAudioSource).tag as MediaItem).title, 'Cape Kumburnu (resolved)');

    // Резолвер вернул null — фолбэк на имя файла.
    trackTitleResolver = (file) async => null;
    final fallback = await assetAudioSource('assets/content/fethiye/bay/audio/no-way/19 - Kumburnu Beach.mp3');
    expect(((fallback as UriAudioSource).tag as MediaItem).title, 'Kumburnu Beach');
  });
}
