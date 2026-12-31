/// Резолв URL аудио языкового пакета (audio-store) в абсолютный.
///
/// Пак хранит root-относительные пути (`/audioguide/audio-store/<locale>/…`),
/// они резолвятся против базы хоста приложения: на web — Uri.base
/// (origin страницы с учётом base-href), на native — продакшен-хост
/// из AppConstants.webAppUrl (B1: раньше такие пути считались ассетами
/// и падали в rootBundle.load).
library;

import 'package:flutter/foundation.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/test_run_env.dart';
import 'audio_url_base_io.dart'
    if (dart.library.js_interop) 'audio_url_base_web.dart';

export 'audio_url_base_io.dart'
    if (dart.library.js_interop) 'audio_url_base_web.dart';


/// Признак удалённого аудио: http(s)-URL или root-относительный путь
/// из языкового пакета (`/audioguide/audio-store/…`). Ассеты бандла
/// (`content/…`, `assets/…`) — не удалённые.
bool isRemoteAudioPath(String path) {
  return path.startsWith('http://') ||
      path.startsWith('https://') ||
      path.startsWith('/');
}


/// Резолв пути аудио в абсолютный URL для удалённых источников.
///
/// http(s) и ассетные пути возвращаются как есть. Root-относительный
/// путь пака (`/audioguide/audio-store/…`) резолвится по стандартным
/// правилам URL против [base] (по умолчанию — платформенной базы):
/// путь с ведущим `/` относится к КОРНЮ хоста, а не к каталогу
/// приложения (N-F13: на хосте, отдающем сборку из корня, файл лежит
/// по полному пути `/audioguide/audio-store/…` — отрезание префикса
/// уводило бы на несуществующий `/audio-store/…`). На проде (база
/// `…/audioguide/`) результат тот же, что и раньше.
String resolveAudioUrl(
  String path, {
  Uri? base,
}) {
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return path;
  }
  if (path.startsWith('/')) {
    final b = base ?? defaultAudioBase();
    return b.resolve(path).toString();
  }
  return path;
}

/// Базовый URL audio-store (тот же, что у контента БД):
/// на web — same-origin `<base-href>audio-store`, вне web — прод-хост.
/// Под flutter test — пустая строка (сеть недоступна, см. dbAudioStoreBaseUrl).
String audioStoreBaseUrl() {
  if (kIsWeb) {
    return Uri.base
        .resolve('${AppConstants.audioBasePath}audio-store')
        .toString();
  }
  if (runningUnderFlutterTest) return '';
  return '${AppConstants.webAppUrl}/audio-store';
}

/// URL файла предложения в audio-store по пути ассета бандла.
///
/// `content/<регион>/<локация>/audio/<way>/poi-NN/NNN.mp3`
///   → `<base>/ru-RU/<регион>/<локация>/<way>/poi-NN/NNN.mp3`
///
/// Бандл несёт только русский контент, поэтому локаль — ru-RU.
/// Пустая база (flutter test) возвращает путь как есть — тесты
/// продолжают видеть ассетные пути.
String audioStoreUrlForBundlePath(String bundlePath,
    {String? baseUrl, String? version}) {
  final base = baseUrl ?? audioStoreBaseUrl();
  if (base.isEmpty) return bundlePath;
  final match = RegExp(r'^content/([^/]+)/([^/]+)/audio/(.+)$')
      .firstMatch(bundlePath);
  if (match == null) return bundlePath;
  final url = '$base/ru-RU/${match[1]}/${match[2]}/${match[3]}';
  // Версия в query — ключ кеша (Cache API и HTTP-кеш): после переозвучки
  // URL меняется, и клиент не играет устаревшие байты из кеша.
  return version == null ? url : '$url?v=$version';
}
