/// Решения фоновой догрузки «все регионы» на карте (TASK MAP-LANG-ICONS).
///
/// Названия точек живут ТОЛЬКО в БД выбранного языка (`content_meta.title`),
/// поэтому пакет всех локаций, собранный для другого языка, в источник
/// попадать не должен — иначе подписи на карте остаются на прежнем языке.
/// Здесь живут чистые предикаты этих решений: виджет только применяет их,
/// а тесты ловят регрессию без браузера.
library;

/// Может ли ГОТОВЫЙ пакет «все регионы» пойти в источник сейчас.
///
/// Годен только свой язык: [bundleLang] — язык, для которого пакет собран,
/// [currentLang] — язык контента на момент решения.
bool allRegionsCacheUsable({
  required bool hasBundle,
  required String? bundleLang,
  required String currentLang,
}) {
  if (!hasBundle || bundleLang == null) {
    return false;
  }

  return bundleLang == currentLang;
}

/// Нужно ли применять ТОЛЬКО ЧТО загруженный пакет «все регионы».
///
/// Загрузка стартует до смены языка контента и идёт секунды: к моменту
/// завершения локаль могла измениться, и результат устарел. Раньше такой
/// результат всё равно применялся (подписи чужого языка), а просьба нового
/// языка молча терялась — на карте оставались объекты одной локации.
bool shouldApplyAllRegionsBundle({
  required bool mounted,
  required bool showAllRegions,
  required String langAtStart,
  required String currentLang,
}) {
  if (!mounted || !showAllRegions) {
    return false;
  }

  return langAtStart == currentLang;
}