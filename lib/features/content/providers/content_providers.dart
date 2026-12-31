import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/logger.dart';
import '../../../core/utils/stress_markup.dart';
import '../../../core/utils/sentence_splitter.dart';
import '../../map/data/map_data_repository.dart';
import '../../poi/models/poi.dart';
import '../../poi/utils/poi_sort.dart';
import '../../trails/models/trail.dart';
import '../models/manifest.dart';
import '../models/region_catalog.dart';
import '../services/catalog_names.dart';
import '../services/content_loader.dart';
import '../services/db_content_service.dart';
import '../services/lang_pack_content.dart';
import '../services/lang_pack_service.dart';
import '../services/markdown_blocks.dart';


/// Текущий выбранный регион.
///
/// Меняется в переключателе регионов на главном экране. При смене
/// региона текущая локация выставляется на первую локацию региона.
final currentRegionIdProvider =
    StateProvider<String>((ref) {
  return kRegionIds.first;
});


/// Текущая выбранная локация (офлайн-пакет).
///
/// Острова (Гемилер, Караджаорен, Кекова) и прибрежные зоны (bay) —
/// все они теперь локации внутри регионов. Меняется переключателем
/// локаций на главном экране или переключателем регионов (тогда —
/// на первую локацию региона). Все контентные провайдеры следят
/// за этим состоянием.
final currentIslandIdProvider =
    StateProvider<String>((ref) {
  return kLocationIds.first;
});


/// Список доступных локаций (id пакетов).
///
/// Мёртвый islandIdsProvider удалён (Q1): нигде не читался,
/// все потребители берут kLocationIds напрямую.


/// Провайдер текущего региона (объект каталога).
final currentRegionProvider =
    Provider<Region>((ref) {
  // `regionById` бросает StateError('Bad state: No element') на
  // неизвестном id — единственный такой источник в коде приложения
  // (AU-X5). Отдаём первый регион и предупреждение с самим id: серый
  // экран хуже, чем честный фолбэк с диагностикой.
  final region = regionByIdOrNull(ref.watch(currentRegionIdProvider));

  if (region == null) {
    AppLogger.warning(
      '[Catalog] регион "${ref.watch(currentRegionIdProvider)}" вне каталога',
    );

    return kRegions.first;
  }

  return region;
});


/// id локаций текущего региона (в порядке каталога).
final currentRegionLocationIdsProvider =
    Provider<List<String>>((ref) {
  return ref.watch(currentRegionProvider).locationIds;
});


/// Манифесты всех регионов.
///
/// Названия — из каталога языка контента (`content_meta.name` через
/// поисковый индекс); в манифесте региона поля name нет.
final regionsProvider =
    FutureProvider<List<Manifest>>((ref) async {

  const loader = ContentLoader();

  final manifests = await Future.wait(
    kRegionIds.map(
      (id) => loader.loadManifest(
        '${regionAssetBase(id)}/manifest.json',
      ),
    ),
  );

  // Имена регионов — из каталога языка контента ВСЕГДА (в т.ч. ru-RU):
  // в манифесте региона поля name нет.
  var result = [
    for (final m in manifests)
      withCatalogRegionName(m, await ref.watch(catalogNamesProvider.future)),
  ];

  if (ref.watch(activePackLocaleProvider) == null) return result;
  final pack = await ref.watch(activePackProvider.future);

  result = [
    for (final m in result)
      if (packRegionName(pack, m.id) case final packed?)
        m.withName(packed)
      else
        m,
  ];
  return result;
});


/// Манифест конкретного региона.
final regionManifestFamily =
    FutureProvider.family<Manifest, String>((
      ref,
      regionId,
    ) async {

  final manifest = await const ContentLoader().loadManifest(
    '${regionAssetBase(regionId)}/manifest.json',
  );

  var named = withCatalogRegionName(
    manifest,
    await ref.watch(catalogNamesProvider.future),
  );

  if (ref.watch(activePackLocaleProvider) == null) return named;
  final pack = await ref.watch(activePackProvider.future);

  final name = packRegionName(pack, regionId);
  if (name != null) named = named.withName(name);

  return named;
});


/// Манифест текущего региона.
final regionContentProvider =
    FutureProvider<Manifest>((ref) async {

  final regionId = ref.watch(currentRegionIdProvider);

  return ref.watch(regionManifestFamily(regionId).future);
});


/// Манифесты локаций текущего региона (в порядке каталога).
///
/// Названия — из каталога языка контента (БД); языковой пак остаётся
/// кешем скачанного.
final regionLocationsProvider =
    FutureProvider<List<Manifest>>((ref) async {

  const loader = ContentLoader();

  final ids = ref.watch(currentRegionLocationIdsProvider);

  final manifests = await Future.wait(
    ids.map(
      (id) => loader.loadManifest(
        '${locationAssetBase(id)}/manifest.json',
      ),
    ),
  );

  // Имена локаций — из каталога языка контента ВСЕГДА (в т.ч. ru-RU):
  // в манифесте локации поля name нет.
  var result = [
    for (final m in manifests)
      withCatalogLocationName(m, await ref.watch(catalogNamesProvider.future)),
  ];

  if (ref.watch(activePackLocaleProvider) == null) return result;
  final pack = await ref.watch(activePackProvider.future);

  result = [
    for (final m in result)
      if (packLocationName(pack, m.id) case final packed?)
        m.withName(packed)
      else
        m,
  ];
  return result;
});


/// Манифесты всех доступных локаций.
///
/// Используется в переключателе локаций на главном экране
/// (название + версия каждого пакета). Название — из каталога языка
/// контента: в манифесте локации поля name нет.
final islandsProvider =
    FutureProvider<List<Manifest>>((ref) async {

  const loader = ContentLoader();

  final manifests = await Future.wait(
    kLocationIds.map(
      (id) => loader.loadManifest(
        '${locationAssetBase(id)}/manifest.json',
      ),
    ),
  );

  // Имена локаций — из каталога языка контента ВСЕГДА (в т.ч. ru-RU):
  // в манифесте локации поля name нет.
  var result = [
    for (final m in manifests)
      withCatalogLocationName(m, await ref.watch(catalogNamesProvider.future)),
  ];

  if (ref.watch(activePackLocaleProvider) == null) return result;
  final pack = await ref.watch(activePackProvider.future);

  result = [
    for (final m in result)
      if (packLocationName(pack, m.id) case final packed?)
        m.withName(packed)
      else
        m,
  ];
  return result;
});


/// Манифест конкретной локации (острова).
final islandManifestFamily =
    FutureProvider.family<Manifest, String>((
      ref,
      islandId,
    ) async {

  final manifest = await const ContentLoader().loadManifest(
    '${locationAssetBase(islandId)}/manifest.json',
  );

  // Имя локации — из каталога языка контента (БД через поисковый индекс)
  // ВСЕГДА, в том числе для ru-RU: в бандле русского дубля имени нет.
  var named = withCatalogLocationName(
    manifest,
    await ref.watch(catalogNamesProvider.future),
  );

  if (ref.watch(activePackLocaleProvider) == null) return named;
  final pack = await ref.watch(activePackProvider.future);

  final name = packLocationName(pack, islandId);
  if (name != null) named = named.withName(name);

  return named;
});


/// Манифест текущей локации.
///
/// Локация выбирается по [currentIslandIdProvider].
final islandContentProvider =
    FutureProvider<Manifest>((ref) async {

  final islandId =
      ref.watch(currentIslandIdProvider);

  return ref.watch(
    islandManifestFamily(islandId).future,
  );
});




/// Репозиторий данных конкретной локации.
final mapDataRepositoryFamily =
    Provider.family<MapDataRepository, String>((
      ref,
      islandId,
    ) {
  return MapDataRepository(
    islandId: islandId,
  );
});




/// Список точек интереса конкретной локации.
final poisFamily =
    FutureProvider.family<List<Poi>, String>((
      ref,
      islandId,
    ) async {
  final pois = await ref
      .watch(mapDataRepositoryFamily(islandId))
      .loadPois();

  // БД Frankfurt — источник текстов ВЫБРАННОГО языка: читаем её всегда,
  // пак только кеширует локализованное (C6: ранний return до БД убран —
  // для ru-RU провайдер пака null, и список точек оставался бундловым).
  // Нет сети и кеша — null, офлайн-first не ломается.
  final db = await ref.watch(dbLocationContentProvider(islandId).future);

  if (db == null || db.isEmpty) {
    // БД недоступна: пак (en) поверх бандла, как раньше.
    if (ref.watch(activePackLocaleProvider) == null) return pois;
    final pack = await ref.watch(packPoisProvider(islandId).future);
    return applyPackToPois(pois, pack);
  }

  final packed = ref.watch(activePackLocaleProvider) == null
      ? pois
      : applyPackToPois(
          pois, await ref.watch(packPoisProvider(islandId).future));

  return applyDbContentToPois(packed, db);
});


/// Список точек интереса текущей локации.
final poisProvider =
    FutureProvider<List<Poi>>((ref) async {

  final islandId =
      ref.watch(currentIslandIdProvider);

  return ref.watch(poisFamily(islandId).future);
});


/// Список маршрутов конкретной локации.
final trailsFamily =
    FutureProvider.family<List<Trail>, String>((
      ref,
      islandId,
    ) async {
  final trails = await ref
      .watch(mapDataRepositoryFamily(islandId))
      .loadTrails();

  final names = await ref.watch(catalogNamesProvider.future);

  // Название маршрута — из каталога языка контента (БД через поисковый
  // индекс); языковой пак остаётся кешем скачанного.
  final named = applyCatalogTrailNames(trails, names, islandId);

  if (ref.watch(activePackLocaleProvider) == null) return named;
  final pack = await ref.watch(activePackProvider.future);

  return applyPackToTrails(named, pack, islandId);
});


/// Список маршрутов текущей локации.
final trailsProvider =
    FutureProvider<List<Trail>>((ref) async {

  final islandId =
      ref.watch(currentIslandIdProvider);

  return ref.watch(trailsFamily(islandId).future);
});


/// Полный текст (статья) достопримечательности.
///
/// Источник — БД Frankfurt (`content_meta.text`) выбранного языка;
/// языковой пак остаётся кешем скачанного. Фолбэка на бандл нет:
/// файлы `text/*.md` удалены из репозитория и из `assets:`
/// (30.11.2026), локальной копии текста не существует.
final poiFullTextProvider =
    FutureProvider.family<String?, ({String islandId, String poiId})>((
      ref,
      args,
    ) async {

  final pois =
      await ref.watch(poisFamily(args.islandId).future);

  final folderNumber =
      folderNumberFor(args.poiId, pois);

  if (folderNumber == 0) {
    return null;
  }

  // ЕДИНЫЙ ИСТОЧНИК ПРАВДЫ — БД Frankfurt выбранного языка. Фолбэка на
  // языковой пак здесь больше нет (находка audit3-ui V3): в живом паке
  // текстов точек не предусмотрено, поэтому ветка всегда давала null —
  // мёртвый код, который при первом же появлении текста в паке молча
  // показал бы его вместо честной ошибки «статья недоступна».
  final db = await ref.watch(dbLocationContentProvider(args.islandId).future);
  final dbArticle = db?.articleOf(args.poiId);

  if (dbArticle == null || dbArticle.trim().isEmpty) return null;
  // Предложения, исключённые владельцем из этого языка, из статьи вырезаем.
  final excluded = db?.exclusionsOf(args.poiId) ?? const <int>[];
  final cut = removeExcludedSentences(dbArticle, excluded.toSet());
  // Полное вырезание — как «статья недоступна», а не пустая строка.
  if (cut.trim().isEmpty) return null;
  return stripStressMarks(cut);
});


/// Полный текст POI СТРУКТУРОЙ блоков (B3.4, 8-й проход):
/// подзаголовки, списки, инлайновая типографика.
final poiFullBlocksProvider =
    FutureProvider.family<List<MdBlock>?, ({String islandId, String poiId})>((
      ref,
      args,
    ) async {

  final pois =
      await ref.watch(poisFamily(args.islandId).future);

  final folderNumber =
      folderNumberFor(args.poiId, pois);

  if (folderNumber == 0) {
    return null;
  }

  // ЕДИНЫЙ ИСТОЧНИК ПРАВДЫ — БД Frankfurt выбранного языка; фолбэка на
  // языковой пак нет намеренно (находка audit3-ui V3, см.
  // poiFullTextProvider выше).
  final db = await ref.watch(dbLocationContentProvider(args.islandId).future);

  List<MdBlock>? blocks;
  final dbArticle = db?.articleOf(args.poiId);

  if (dbArticle != null && dbArticle.trim().isNotEmpty) {
    // Предложения, исключённые владельцем из этого языка, из статьи вырезаем.
    final excluded = db?.exclusionsOf(args.poiId) ?? const <int>[];
    final cut = removeExcludedSentences(dbArticle, excluded.toSet());
    // Полное вырезание — как «статья недоступна», а не пустой список блоков.
    if (cut.trim().isNotEmpty) {
      blocks = parseMarkdownBlocks(stripStressMarks(cut));
    }
  }

  // Окраски ударений здесь НЕТ (решение владельца 30.11.2026):
  // красные/синие буквы видит только администратор в админке, клиенту
  // статья отдаётся обычным текстом. Метки U+0301 для озвучки считает
  // конвейер из stress_places отдельно (`tool/stress_marks.py`).
  return blocks;
});
