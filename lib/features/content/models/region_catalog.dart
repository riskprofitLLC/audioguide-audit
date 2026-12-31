/// Каталог регионов и локаций.
///
/// Приложение устроено в два уровня:
///   1. Регион — географическая область (залив, архипелаг),
///      со своей офлайн-картой и списком локаций.
///   2. Локация — офлайн-пакет `content/<регион>/<локация>/`
///      со своим манифестом, POI, маршрутами, аудио и фото.
///
/// Файловая структура повторяет вложенность приложения:
/// `content/<region_id>/<location_id>/…`. Список статический,
/// потому что ассеты собираются в приложение на этапе сборки.
///
/// Чтобы добавить регион:
/// 1. Создать `content/<region_id>/` (региональный манифест, карта);
/// 2. Прописать ассеты в `pubspec.yaml`;
/// 3. Добавить регион в [kRegions] со списком [Region.locationIds].
///
/// Чтобы добавить локацию:
/// 1. Создать пакет `content/<region_id>/<location_id>/`;
/// 2. Прописать ассеты пакета в `pubspec.yaml`;
/// 3. Добавить id в [Region.locationIds] нужного региона.
library;

import '../../../l10n/app_localizations.dart';

class Region {

  const Region({
    required this.id,
    required this.locationIds,
  });


  final String id;


  /// id локаций региона в порядке показа.
  ///
  /// Названия региона и локаций в каталоге НЕ хранятся: единственный
  /// источник — БД (`content_meta`, field=`name`) на язык контента,
  /// см. `catalogNamesProvider` (`services/catalog_names.dart`).
  final List<String> locationIds;
}


const List<Region> kRegions = [
  Region(
    id: 'fethiye',
    locationIds: ['bay', 'gemiler'],
  ),
  Region(
    id: 'lykia',
    locationIds: [
      'coast',
      'kekova',
    ],
  ),
  Region(
    id: 'caria',
    locationIds: [
      'dalaman',
      'marmaris',
    ],
  ),
  Region(
    id: 'pamphylia',
    locationIds: [
      'demre-finike',
      'finike-antalya',
      'antalya',
    ],
  ),
  Region(
    id: 'kilikia',
    locationIds: [
      'antalya-gazipasha',
      'gazipasha-tashuju',
      'tashuju-mersin',
    ],
  ),
];


/// Все id регионов — выведены из [kRegions].
List<String> get kRegionIds => [for (final region in kRegions) region.id];


/// Все локации (пакеты контента) всех регионов — выведены из
/// [kRegions], чтобы не дублировать источник истины.
List<String> get kLocationIds => [
      for (final region in kRegions) ...region.locationIds,
    ];


Region regionById(String regionId) {
  return kRegions.firstWhere((r) => r.id == regionId);
}


/// Регион по id или `null` — такого региона в каталоге нет.
///
/// `regionById` на неизвестном id бросает `StateError('Bad state:
/// No element')` — это ЕДИНСТВЕННЫЙ источник такой ошибки в коде
/// приложения (AU-X5). Внешний id (URL, хранилище, индекс поиска,
/// ответ БД, манифест с диска) обязан идти через этот вариант.
Region? regionByIdOrNull(String regionId) {
  for (final region in kRegions) {
    if (region.id == regionId) return region;
  }
  return null;
}


Region regionOfLocation(String locationId) {
  return kRegions.firstWhere(
    (r) => r.locationIds.contains(locationId),
  );
}


/// Локация каталога по id или `null` — такой локации в каталоге нет.
///
/// Пара `regionOfLocationOrNull`/`regionByIdOrNull` закрывает класс
/// ошибок `Bad state: No element` в коде приложения: см. [regionByIdOrNull].
Region? regionOfLocationOrNull(String locationId) {
  for (final region in kRegions) {
    if (region.locationIds.contains(locationId)) return region;
  }
  return null;
}


/// Параметр `?island=` из глубокой ссылки (`/poi/:id`, `/trail/:id`).
///
/// Неизвестный id (локация удалена из каталога, напр. «karacaoren»
/// из старой ссылки) не должен попадать в контентные провайдеры:
/// `regionOfLocation` бросает StateError, и страница падает серым
/// экраном. Неизвестное значение отбрасывается (→ `null`), страница
/// берёт текущую локацию — как в `MapWidget._syncIslandFromWidget`.
String? sanitizeIslandParam(String? raw) {
  if (raw == null) {
    return null;
  }

  if (!kLocationIds.contains(raw)) {
    return null;
  }

  return raw;
}


/// Пакет локации: `content/<region_id>/<location_id>`.
String locationAssetBase(String locationId) {
  final region = regionOfLocation(locationId);
  return 'content/${region.id}/$locationId';
}


/// Пакет региона: `content/<region_id>`.
String regionAssetBase(String regionId) {
  return 'content/$regionId';
}

/// Локализованное название региона для виджетов (ARB, en/ru).
///
/// ⚠️ Это дубль имени из БД (`content_meta`, entity=`region`) — оставлен
/// только как мгновенный фолбэк первого кадра: бандл читается синхронно,
/// а индекс языка контента — асинхронно. Единый источник имён каталога —
/// `catalogNamesProvider` (`services/catalog_names.dart`); неизвестный id
/// отдаёт сам id, а не русский дубль.
String regionNameL10n(AppLocalizations l10n, String id) {
  return switch (id) {
    'fethiye' => l10n.regionFethiye,
    'lykia' => l10n.regionLykia,
    'caria' => l10n.regionCaria,
    'pamphylia' => l10n.regionPamphylia,
    'kilikia' => l10n.regionKilikia,
    _ =>
      kRegions.firstWhere((r) => r.id == id, orElse: () => kRegions.first).id,
  };
}

/// Локализованное море региона для виджетов (ARB, en/ru).
String regionSeaL10n(AppLocalizations l10n, String id) {
  return l10n.seaMediterranean;
}

/// Локализованное название страны из манифеста контента (ARB, en/ru).
/// В манифесте страна задана русским литералом («Турция», «Россия»),
/// поэтому маппинг идёт по этому значению; неизвестная страна — как есть,
/// пустая — фолбэк [AppLocalizations.countryFallback].
String countryL10n(AppLocalizations l10n, String? country) {
  return switch (country) {
    'Турция' => l10n.countryTurkey,
    'Россия' => l10n.countryRussia,
    null || '' => l10n.countryFallback,
    _ => country,
  };
}
