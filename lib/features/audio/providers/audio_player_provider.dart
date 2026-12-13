import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../content/services/lang_pack_service.dart';
import '../../settings/providers/language_pack_provider.dart';
import '../../settings/providers/locale_provider.dart';
import '../services/audio_player_service.dart';


/// Провайдер сервиса голосового гида.
///
/// Один экземпляр на всё приложение — переключение аудио
/// между экранами не прерывает воспроизведение.
final audioPlayerServiceProvider =
    Provider<AudioPlayerService>((ref) {

  final service = AudioPlayerService();

  // N9-A2: пока целевая локаль — языковой пак (активен или ещё качается),
  // bundle mp3 не заиграют — сервис не префетчит их ради длительностей
  // (иначе холодный старт en-устройства в окне докачки тянул весь трек
  // из бандла, ~1.7–3 МБ, который никогда не звучал).
  bool remotePackInUse() {
    String? packFor(Locale locale) {
      final pack = packLocaleForUiLocale(locale);
      return (pack != null && pack != 'ru-RU') ? pack : null;
    }
    if (packFor(ref.read(localeProvider)) != null) return true;
    final pending = ref.read(pendingLocaleProvider);
    return pending != null && packFor(pending) != null;
  }

  void syncFlag() => service.setRemotePackInUse(remotePackInUse());

  syncFlag();
  ref.listen(localeProvider, (_, _) => syncFlag());
  ref.listen(pendingLocaleProvider, (_, _) => syncFlag());
  ref.listen(cachedLanguagePacksProvider, (_, _) => syncFlag());

  ref.onDispose(service.dispose);

  return service;
});
