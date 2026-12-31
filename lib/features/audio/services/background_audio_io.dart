import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'pack_audio_cache.dart';

import '../../../l10n/app_localizations.dart';
import '../../settings/providers/locale_provider.dart';
import '../../settings/services/app_settings.dart';

/// Локаль фоновых уведомлений (медиа-сессия, lock screen): задаётся
/// из приложения при смене языка, дефолт — ru.
Locale backgroundAudioLocale = const Locale('ru');

/// O1 (аудит 7): стартовая локаль фоновых уведомлений — реальная локаль
/// приложения на момент создания канала (сохранённый выбор > системная
/// > ru), а не дефолт 'ru': иначе системное имя канала Android навсегда
/// остаётся русским у en-first пользователей.
Locale initialBackgroundAudioLocale() => resolveAppLocale(
      savedCode: AppSettings().read('app_locale'),
      systemLocale: WidgetsBinding.instance.platformDispatcher.locale,
    );

/// Титул текущего трека для медиа-уведомления (N5): локализованное
/// название точки задаёт приложение при старте трека; пока null —
/// фолбэк на имя файла ([titleFromAssetPath]).
String? backgroundAudioTrackTitle;

/// L8: асинхронный резолвер титула трека — приложение подставляет его из
/// background_audio_title_watcher. Источники аудио ждут резолвер ДО
/// создания MediaItem, поэтому медиа-уведомление на первом эмишене уже
/// несёт локализованный титул точки, а не имя файла (холодный poisFamily).
Future<String?> Function(String file)? trackTitleResolver;

/// Титул для MediaItem: резолвер (L8) → выставленный титул трека → имя файла.
Future<String> _mediaItemTitle(String file) async {
  final resolved =
      trackTitleResolver != null ? await trackTitleResolver!(file) : null;
  return resolved ?? backgroundAudioTrackTitle ?? titleFromAssetPath(file);
}

AppLocalizations get _bgL10n => lookupAppLocalizations(backgroundAudioLocale);

/// Включает фоновое воспроизведение: медиа-уведомление и контролы
/// на экране блокировки. Вызывается один раз из main() до runApp.
Future<void> initBackgroundAudio() async {
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.islandguide.island_guide.channel.audio',
    androidNotificationChannelName: _bgL10n.audioGuide,
    androidNotificationChannelDescription: _bgL10n.audioPlaybackNotification,
    // Уведомление не смахивается, пока трек играет — сервис держит
    // foreground и Android не глушит звук при заблокированном экране.
    androidNotificationOngoing: true,
    // На паузе сервис не снимается: трек возобновляется с lock screen.
    androidStopForegroundOnPause: false,
  );
}

/// Источник ассета с тегом MediaItem — по нему audio_service строит
/// уведомление и экран блокировки (название точки вместо пути к файлу).
Future<AudioSource> assetAudioSource(
  String path,
) async =>
    AudioSource.asset(
      path,
      tag: MediaItem(
        id: path,
        title: await _mediaItemTitle(path),
        artist: _bgL10n.audioGuideAppName,
      ),
    );

/// N10: на native blob URL не используются (файлы играются по file-URI) —
/// заглушка для единого API barrel-экспорта.
void releaseAllCachedBlobUrls() {}


/// Источник из локального кеша языкового пакета (S4): файл из
/// documents dir играется по file-URI — так трек доступен офлайн
/// после первого прослушивания. Байты [bytes] — уже закешированные
/// (их записал PackAudioFetcher); если файла нет, пишем их сами.
Future<AudioSource> cachedRemoteAudioSource(
  String url,
  Uint8List bytes,
) async {
  final storage = createPackAudioCacheStorage();
  var path = await storage.cachedFilePath(url);
  if (path == null) {
    await storage.write(url, bytes);
    path = await storage.cachedFilePath(url);
  }
  // N7-A3: двойной сбой (кеш недоступен И временная копия не записалась)
  // — явная ошибка вместо разыменования null: она уйдёт в errorStream
  // плеера, UI покажет «Не удалось воспроизвести аудио».
  if (path == null) {
    throw StateError(
      'Локальный файл аудио недоступен (кеш и временная копия): $url',
    );
  }
  return AudioSource.uri(
    Uri.file(path),
    tag: MediaItem(
      id: url,
      title: await _mediaItemTitle(url),
      // N5: artist шёл хардкод-русским литералом — теперь ARB через
      // локаль фоновых уведомлений, как в соседних источниках.
      artist: _bgL10n.audioGuideAppName,
    ),
  );
}


/// «01 - Fethiye.mp3» → «Fethiye»: имя файла без номера папки и расширения.
String titleFromAssetPath(
  String path,
) {
  final base = path.split('/').last;

  final noExt = base.contains('.')
      ? base.substring(0, base.lastIndexOf('.'))
      : base;

  final dash = noExt.indexOf(' - ');

  return dash >= 0 ? noExt.substring(dash + 3) : noExt;
}
