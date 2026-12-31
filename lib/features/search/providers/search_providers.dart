import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../content/models/region_catalog.dart';
import '../../content/services/db_content_service.dart';
import '../../content/services/lang_pack_content.dart';
import '../../content/services/lang_pack_service.dart';
import '../../settings/providers/locale_provider.dart';
import '../models/search_index_entry.dart';
import '../services/search_db_texts.dart';
import '../services/search_index_loader.dart';

/// Поисковый индекс всего каталога (A10.2, 8-й проход).
///
/// Компактные готовые индексы локаций вместо подписки на
/// poisFamily/trailsFamily всех локаций: на native прежняя схема
/// при первом запросе запускала холодный сидинг всех 9 пакетов.
/// Грузится один раз за сессию; поиск больше не будит сидинг.
final searchIndexProvider = FutureProvider<List<SearchIndexEntry>>((
  ref,
) async {
  // Индекс языка контента: названия в нём из БД того же языка. Смена
  // локали перезагружает индекс — поиск не остаётся на русском.
  final lang = packLocaleForUiLocale(ref.watch(localeProvider));
  return loadSearchIndex(contentLang: lang);
});

/// Записи индекса с именами каталога из языкового пака — БЕЗ текстов точек.
///
/// Нужно «Недавним»: их строки не должны ради пяти записей тянуть контент
/// всех локаций каталога из БД.
final searchCatalogEntriesProvider =
    Provider<AsyncValue<List<SearchIndexEntry>>>((ref) {
  final indexAsync = ref.watch(searchIndexProvider);
  if (indexAsync is! AsyncData<List<SearchIndexEntry>>) return indexAsync;

  if (ref.watch(activePackLocaleProvider) == null) return indexAsync;

  final manifest = ref.watch(activePackProvider).valueOrNull;
  final packByIsland = ref.watch(packAllPoisProvider).valueOrNull;
  if (manifest == null || packByIsland == null) return indexAsync;

  return AsyncData(
    applyPackToSearchEntries(indexAsync.value, manifest, packByIsland),
  );
});

/// Канонический ключ набора локаций: отсортированный список через `|`.
///
/// Семейство провайдеров сравнивает аргумент через `==`, а у списка это
/// идентичность объекта — новый список на каждую сборку создавал бы новую
/// ветку семейства и вечную загрузку. Строка-ключ стабильна.
String dbIslandsKey(Iterable<String> islands) {
  final unique = islands.where((id) => id.isNotEmpty).toSet().toList()..sort();
  return unique.join('|');
}

/// Контент БД только локаций ключа [dbIslandsKey] (для «Недавних»).
///
/// Упавшая или недоступная локация даёт null — её записи в выдачу не идут.
final dbContentForIslandsProvider =
    FutureProvider.family<Map<String, DbLocationContent?>, String>(
        (ref, key) async {
  final islands = key.split('|').where((id) => id.isNotEmpty).toList();

  // Правка в БД перечитывает и «недавние» — только затронутые локации.
  for (final island in islands) {
    ref.watch(dbContentRevisionProvider(island));
  }

  final perIsland = await Future.wait(
    islands.map((island) async {
      try {
        return await ref.watch(dbLocationContentProvider(island).future);
      } catch (_) {
        // Локация недоступна — пропускаем её в выдаче.
        return null;
      }
    }),
  );

  return {
    for (var i = 0; i < islands.length; i++) islands[i]: perIsland[i],
  };
});

/// Контент локаций из БД для поиска (TASK SEARCH-INDEX-NO-TEXTS).
///
/// Названия точек и фрагменты описаний живут только в БД, поэтому поиск
/// берёт их из того же ответа `/content/location/<island>`, что читатель —
/// с кешем устройства (офлайн-first). Локации грузятся параллельно; упавшая
/// или недоступная локация даёт null и просто не участвует в выдаче.
final searchDbContentProvider =
    FutureProvider<Map<String, DbLocationContent?>>((ref) async {
  // Правка в БД перечитывает и поиск — только затронутые локации.
  for (final locationId in kLocationIds) {
    ref.watch(dbContentRevisionProvider(locationId));
  }

  // Таймаут на локацию: одна медленная/зависшая БД не должна
  // блокировать весь поиск — такая локация просто выпадает из выдачи.
  final perLocation = await Future.wait(
    kLocationIds.map((locationId) async {
      try {
        return await ref
            .watch(dbLocationContentProvider(locationId).future)
            .timeout(const Duration(seconds: 8), onTimeout: () => null);
      } catch (_) {
        // Таймаут/ошибка БД — локация без названий, не роняем поиск.
        return null;
      }
    }),
  );

  return {
    for (var i = 0; i < kLocationIds.length; i++)
      kLocationIds[i]: perLocation[i],
  };
});

/// Частично загруженный контент БД для поиска: карта локация → контент
/// обновляется по мере прихода ответов, не дожидаясь всех 12 локаций.
///
/// Одна медленная локация больше не задерживает точки остальных.
final searchDbContentPartialProvider = Provider<
    ({Map<String, DbLocationContent?> byLocation, bool loading})>((ref) {
  final byLocation = <String, DbLocationContent?>{};
  var loading = false;

  for (final locationId in kLocationIds) {
    ref.watch(dbContentRevisionProvider(locationId));
    final async = ref.watch(dbLocationContentProvider(locationId));
    if (async.isLoading) loading = true;
    byLocation[locationId] = async.valueOrNull;
  }

  return (byLocation: byLocation, loading: loading);
});

/// Записи поиска, готовые к матчингу: индекс + имена пака + тексты точек
/// из БД.
///
/// Намеренно СИНХРОННЫЙ Provider (AsyncValue): новый FutureProvider,
/// await'ящий `.future` предзагруженного searchIndexProvider, под FakeAsync
/// в тестах зависает навсегда (future чужой зоны, см. AGENTS.md Testing).
final searchEntriesProvider =
    Provider<AsyncValue<List<SearchIndexEntry>>>((ref) {
  final catalogAsync = ref.watch(searchCatalogEntriesProvider);
  if (catalogAsync is! AsyncData<List<SearchIndexEntry>>) return catalogAsync;

  // Тексты точек из БД: пока они грузятся (или БД недоступна), имена
  // каталога уже доступны — локации и маршруты находятся сразу, точки
  // добавляются по мере прихода названий.
  final db = ref.watch(searchDbContentPartialProvider);

  return AsyncData(
    applyDbTextsToSearchEntries(
      catalogAsync.value,
      (locationId) => db.byLocation[locationId],
    ),
  );
});