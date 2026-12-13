/// Пути аудио админки: файлы предложений живут в audio-store с локалью в
/// начале (`…/audio-store/<locale>/<регион>/<локация>/<way|no-way>/<poi>/NNN.mp3`),
/// а манифест сверки «текст ↔ аудио» — в репозитории контента, где сегмента
/// локали нет, зато есть каталог `audio/`. Здесь — перевод одного в другое.
library;

/// Путь манифеста предложений в репозитории из пути аудио БД.
///
/// `https://…/audio-store/en-US/fethiye/gemiler/way/poi-01/manifest.json`
/// → `content/fethiye/gemiler/audio/way/poi-01/manifest.json`.
///
/// Не аудио-путь (нет маркера `/audio-store/`) — null.
String? repoSentenceManifestPath(String path) {
  const marker = '/audio-store/';

  final idx = path.indexOf(marker);

  if (idx < 0) return null;

  final rest = path.substring(idx + marker.length);

  // Первый сегмент после маркера — локаль (`ru-RU`/`en-US`), в репозитории
  /// её нет.
  final slash = rest.indexOf('/');

  if (slash <= 0) return null;

  var tail = rest.substring(slash + 1);

  // В audio-store каталога `audio/` нет, в репозитории — есть.
  if (!tail.contains('/audio/')) {
    tail = tail
        .replaceFirst('/no-way/', '/audio/no-way/')
        .replaceFirst('/way/', '/audio/way/');
  }

  return 'content/$tail';
}