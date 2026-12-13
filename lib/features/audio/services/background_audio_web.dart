import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:just_audio/just_audio.dart';
import 'package:web/web.dart' as web;

import 'blob_url_registry.dart';
import '../../settings/providers/locale_provider.dart';
import '../../settings/services/app_settings.dart';

/// Web: фоновый режим не настраиваем — just_audio_background
/// на web не подключаем, воспроизведение при скрытой вкладке
/// работает средствами HTML5-аудио.
Future<void> initBackgroundAudio() async {}

/// Держатель локали фоновых уведомлений — часть общего API
/// (см. background_audio_io.dart); на web не используется, нужен
/// только для единообразия поверхности barrel-экспорта.
Locale backgroundAudioLocale = const Locale('ru');

/// O1 (аудит 7): часть общего API — см. background_audio_io.dart.
/// На web не используется (медиа-сессии нет), нужна для единообразия.
Locale initialBackgroundAudioLocale() => resolveAppLocale(
      savedCode: AppSettings().read('app_locale'),
      systemLocale: WidgetsBinding.instance.platformDispatcher.locale,
    );

/// Держатель титула трека — часть общего API (N5); на web медиа-сессии
/// нет, нужен только для единообразия поверхности barrel-экспорта.
String? backgroundAudioTrackTitle;

/// L8: резолвер титула трека — часть общего API (см. background_audio_io.dart);
/// на web не используется, нужен только для единообразия barrel-экспорта.
Future<String?> Function(String file)? trackTitleResolver;

Future<AudioSource> assetAudioSource(
  String path,
) async =>
    AudioSource.asset(path);


/// N10: реестр blob URL из кеша пакета — каждый URL освобождается ровно
/// один раз и никогда, пока в использовании (повторный acquire того же
/// URL возвращает живой blob без revoke).
final BlobUrlRegistry _blobUrls = BlobUrlRegistry(
  create: (bytes) =>
      web.URL.createObjectURL(web.Blob([Uint8List.fromList(bytes).toJS].toJS)),
  revoke: (url) => web.URL.revokeObjectURL(url),
);


/// Освобождает все живые blob URL кешированных треков (ровно по разу).
void releaseAllCachedBlobUrls() => _blobUrls.releaseAll();


/// Источник из локального кеша языкового пакета (S4): байты из
/// Cache API оборачиваются в blob URL — HTML5-элемент играет их
/// офлайн после первого прослушивания.
Future<AudioSource> cachedRemoteAudioSource(
  String url,
  Uint8List bytes,
) async {
  // N10: тот же URL переиспользует живой blob (без revoke — он может ещё
  // играть); новый URL освобождает прежний, т.к. источник сейчас меняется.
  final blobUrl = _blobUrls.acquire(url, bytes);
  return AudioSource.uri(Uri.parse(blobUrl));
}
