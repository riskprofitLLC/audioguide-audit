import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/audio/providers/audio_player_provider.dart';
import '../features/audio/services/background_audio.dart';
import '../features/content/providers/content_providers.dart';
import '../features/poi/models/poi.dart';

/// Титул текущего трека для медиа-уведомления/lock screen (N5):
/// локализованное название точки (из активного языкового пакета, если
/// он скачан — см. [poisFamily]) вместо имени файла-ассета.
///
/// KeepAlive-провайдер читается один раз при старте приложения
/// (`IslandGuideApp`) и живёт всю сессию: титул обязан обновляться
/// и от автогида, и от мини-плеера, и от карточки на странице точки.
final backgroundAudioTitleWatcherProvider = StreamProvider<void>((ref) {
  final service = ref.read(audioPlayerServiceProvider);

  final controller = StreamController<void>.broadcast();

  ref.onDispose(controller.close);

  // L8: резолвер регистрируем глобально — источники аудио
  // (assetAudioSource/cachedRemoteAudioSource) ждут его ДО создания
  // MediaItem, поэтому уведомление на первом эмишене уже с титулом точки,
  // даже когда poisFamily ещё холодный.
  Future<String?> resolver(String file) => _resolveTrackTitle(ref, file);
  trackTitleResolver = resolver;
  ref.onDispose(() {
    if (identical(trackTitleResolver, resolver)) {
      trackTitleResolver = null;
    }
  });

  final sub = service.currentFileStream.listen((file) async {
    if (file == null) {
      backgroundAudioTrackTitle = null;
      return;
    }

    final resolved = await _resolveTrackTitle(ref, file);

    backgroundAudioTrackTitle = resolved;
  });

  controller.onCancel = () async {
    await sub.cancel();
  };

  return controller.stream;
});

/// Путь аудио → локализованный титул точки или null.
///
/// Логический путь трека всегда бандл-формы
/// `content/<регион>/<локация>/audio/<way>/<poi-XX>[/NNN].mp3` —
/// даже для треков языкового пакета (у pack-точек `audio` — тот же
/// логический путь, см. build_lang_pack.py).
Future<String?> _resolveTrackTitle(Ref ref, String file) async {
  final parts = file.split('/');

  if (parts.length < 5 || parts[0] != 'content' || parts[3] != 'audio') {
    return null;
  }

  final location = parts[2];

  final poiMatch = RegExp(r'poi-\d+').firstMatch(file);

  if (poiMatch == null) {
    return null;
  }

  final poiId = poiMatch.group(0)!;

  final List<Poi> pois;

  try {
    pois = await (loadTrackPoisForTest ??
        (String loc) => ref.read(poisFamily(loc).future))(location);
  } catch (_) {
    // Точки не загрузились — заголовок уведомления не обновляем.
    return null;
  }

  for (final poi in pois) {
    if (poi.id == poiId) {
      return poi.title;
    }
  }

  return null;
}

/// Подмена загрузки списка POI (только тесты): глобальные карты
/// и сидинг не задействуются.
@visibleForTesting
Future<List<Poi>> Function(String location)? loadTrackPoisForTest;
