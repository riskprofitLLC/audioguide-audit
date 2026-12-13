/// Решения плавного перехода карты между локациями (TASK L).
///
/// Жалоба владельца: при переключении локаций на главной «карта
/// дёргается». Корень — полный сброс оверлеев при смене локации:
/// build подменяет живую MapLibreMap лоадером, платформенная вьюха
/// пересоздаётся, стиль грузится заново, POI/маршруты мигают,
/// камера прыгает. Решения ниже вынесены из виджета, чтобы их
/// можно было проверить без платформенной карты.
library;

/// Мягкая смена локации на ЖИВОЙ карте вместо полного сброса.
///
/// Полный сброс обнуляет данные и флаги оверлеев — build уходит в
/// лоадер и вьюха пересоздаётся. Пока карта жива и оверлеи
/// добавлены — данные источника обновляются на месте
/// (`setGeoJsonSource`), слои не удаляются.
///
/// Подсветка (`?poi=`/`?trail=`) требует перекраски слоёв и
/// подвода камеры к объекту — там остаётся полный путь.
bool useSoftIslandSwitch({
  required bool controllerAlive,
  required bool overlaysAdded,
  required bool hasHighlight,
}) {
  return controllerAlive && overlaysAdded && !hasHighlight;
}

/// Плавный подлёт камеры к границам новой локации.
///
/// Живая карта игнорирует `initialCameraPosition` — новая камера
/// доезжает только анимацией. Подлёт нужен, когда fit посчитан и
/// посчитан НЕ под текущую локацию.
bool shouldAnimateCameraToFit({
  required bool mapAlive,
  required bool fitReady,
  required String? fittedIsland,
  required String islandId,
}) {
  return mapAlive && fitReady && fittedIsland != islandId;
}

/// Смена РЕГИОНА (а не локации внутри него) — нужен полный переход
/// со «бумажной» шторкой и новым стилем (pmtiles другого региона).
/// Сравниваем по региону каталога: `regionOfLocation` из region_catalog.
bool isRegionChange({
  required String configuredIslandId,
  required String nextIslandId,
  required String Function(String islandId) regionOf,
}) {
  if (configuredIslandId == nextIslandId) {
    return false;
  }

  return regionOf(configuredIslandId) != regionOf(nextIslandId);
}

/// Поколение переключения: быстрые тапы A→B→C — каждый новый старт
/// увеличивает gen, устаревшая операция после await видит
/// `gen != currentGen` и не трогает камеру/источники/шторку.
class SwitchGeneration {
  int _gen = 0;

  int get current => _gen;

  int next() => ++_gen;

  bool isCurrent(int gen) => gen == _gen;
}

/// Устарел ли колбэк смены региона после await: поколение сменилось
/// (быстрые тапы A→B→C) или виджет разmounted — тогда шторку, камеру и
/// источники трогать нельзя, их завершает колбэк актуального поколения.
bool isStaleRegionSwitch(
  SwitchGeneration switchGen,
  int capturedGen, {
  required bool mounted,
}) {
  return !mounted || !switchGen.isCurrent(capturedGen);
}