/// Оркестрация CRUD-операций админ-панели поверх [GitHubContentService]:
/// создание/удаление локаций и точек, правка метаданных POI.
///
/// Структура пакета (poi.json, манифесты) уходит коммитом, а ТЕКСТЫ —
/// в БД Frankfurt: `content_meta`, `sentence_content`, `stress_places`
/// (решение владельца 30.11.2026 — БД единственный источник). Поэтому
/// CRUD обязан создавать и удалять строки БД, а не только коммит.
/// Структура (координаты, категория, фото) уходит одним коммитом в ветку
/// правок `content-edits`, а ТЕКСТЫ живут в БД Frankfurt: название и статья
/// новой точки пишутся в `content_meta` языка, выбранного в админке
/// ([lang] — от общей локали приложения), иначе редактор не откроет
/// созданную точку («статьи нет в БД»).
///
/// Чистые преобразования — в [admin_content_crud.dart].
library;

import '../../content/models/region_catalog.dart';
import 'admin_lang.dart' show kAdminFallbackLang;
import 'admin_content_crud.dart';
import 'admin_user_exception.dart';
import 'content_db_service.dart'
    show ContentDbService, SentenceContentRow, kContentLangs;
import 'content_db_service.dart';
import 'github_content_service.dart';
import 'sentence_numbering.dart' show parseSentences;
import '../../../core/utils/logger.dart';
import 'exclusions_db_service.dart';
import 'stress_db_service.dart';

/// Параметры новой точки из диалога.
class NewPoiInput {

  const NewPoiInput({
    required this.title,
    required this.latitude,
    required this.longitude,
    this.radius,
    this.category,
    this.number,
  });

  final String title;

  final double latitude;

  final double longitude;

  final double? radius;

  final String? category;

  final int? number;
}

/// Метаданные точки для диалога редактирования.
class PoiMetaInput {

  const PoiMetaInput({
    required this.title,
    required this.latitude,
    required this.longitude,
    this.radius,
    this.category,
    this.number,
  });

  final String title;

  final double latitude;

  final double longitude;

  final double? radius;

  final String? category;

  final int? number;
}

class AdminContentOps {

  AdminContentOps(
    this._service, {
    ContentDbService? contentDb,
    StressDbService? stressDb,
    ExclusionsDbService? exclusionsDb,
    String lang = kAdminFallbackLang,
  })  : _contentDb = contentDb,
        _stressDb = stressDb,
        _exclusionsDb = exclusionsDb,
        _lang = lang;

  final GitHubContentService _service;

  /// БД текстов: без него CRUD не создаёт строки content_meta /
  /// sentence_content, и созданная точка не откроется в редакторе.
  final ContentDbService? _contentDb;

  /// БД ударений: при удалении точки чистим stress_places.
  final StressDbService? _stressDb;

  /// БД исключений из языков: при удалении точки чистим sentence_exclusions.
  final ExclusionsDbService? _exclusionsDb;

  /// Язык строк БД, которые создаёт CRUD (от общей локали приложения).
  final String _lang;

  /// База текстов: название и статья точки создаются на языке,
  /// выбранном в админке (общая локаль приложения).
  // (дублирующие объявления убраны при мерже — см. конструктор выше)

  String _poiJsonPath(String locationId) =>
      '${locationAssetBase(locationId)}/poi.json';

  String _regionManifestPath(String regionId) =>
      'content/$regionId/manifest.json';

  /// Строки БД новой точки: название в content_meta КАЖДОГО языка
  /// контента (ru-RU/en-US/tr-TR/de-DE), стартовый текст и его предложения —
  /// на выбранном в админке языке. Без них редактор не откроет
  /// созданную точку: фолбэков на git/бандл нет.
  Future<void> _createPoiContent(
    String locationId,
    String poiId,
    String title,
  ) async {
    final db = _contentDb;

    if (db == null || !db.isAvailable) {
      return;
    }

    final starter = newPoiTextContent(title);

    for (final lang in kContentLangs) {
      await db.putArticle(locationId, poiId, lang, title: title);
    }

    // Язык создаваемых строк — от общей локали приложения: CRUD на
    // английском интерфейсе создаёт точку сразу читаемой на en-US.
    await db.putArticle(
      locationId,
      poiId,
      _lang,
      title: title,
      text: starter,
    );

    final sentences = parseSentences(starter);

    await db.putSentences([
      for (final sentence in sentences)
        SentenceContentRow(
          island: locationId,
          poi: poiId,
          sentence: sentence.number,
          lang: _lang,
          text: sentence.text,
        ),
    ]);
  }

  /// Удаление строк точки из БД во ВСЕХ таблицах: статья и предложения
  /// (`content_meta` / `sentence_content`) и выделения (`stress_places`).
  /// Иначе удалённая точка оставляет сирот, которые всплывут в чужих
  /// сверках и панелях слов.
  Future<void> _deletePoiContent(String locationId, String poiId) async {
    final db = _contentDb;

    if (db != null && db.isAvailable) {
      await db.deletePoiContent(locationId, poiId);
    }

    final stress = _stressDb;

    if (stress != null && stress.isAvailable) {
      await stress.deletePoiPlaces(locationId, poiId);
    }

    final exclusions = _exclusionsDb;

    if (exclusions != null && exclusions.isAvailable) {
      try {
        await exclusions.clearPoiExclusions(locationId, poiId);
      } catch (e) {
        // Сироты в sentence_exclusions не должны ронять удаление точки.
        AppLogger.warning(
          '[AdminContentOps] исключения $locationId/$poiId не удалены: $e',
        );
      }
    }
  }

  Future<String> _requireFile(String path) async {
    final file = await _service.fetchFile(path);

    if (file == null) {
      throw AdminUserException(AdminErrorCode.fileUnavailable, params: {'path': path});
    }

    return file.content;
  }

  // --- локации ---

  /// Создаёт локацию: манифест + пустые poi.json/trails.geojson +
  /// запись в манифесте региона + id в Dart-каталоге.
  Future<void> createLocation({
    required String regionId,
    required String locationId,
    required String name,
  }) async {

    if (!isValidLocationId(locationId)) {
      throw const AdminUserException(AdminErrorCode.invalidLocationId);
    }

    final regionRaw = await _requireFile(_regionManifestPath(regionId));

    final catalogRaw = await _requireFile(kRegionCatalogPath);

    final base = 'content/$regionId/$locationId';

    await _service.commitChanges(
      message: 'Админка: новая локация $locationId ($name)',
      files: [
        GhCommitFile(
          path: _regionManifestPath(regionId),
          content: addLocationToRegionManifest(regionRaw, locationId),
        ),
        GhCommitFile(
          path: kRegionCatalogPath,
          content: addLocationIdToCatalog(catalogRaw, regionId, locationId),
        ),
        GhCommitFile(
          path: '$base/manifest.json',
          content: buildLocationManifestJson(locationId, name),
        ),
        GhCommitFile(path: '$base/poi.json', content: emptyPoiJson),
        GhCommitFile(
          path: '$base/trails.geojson',
          content: emptyTrailsGeoJson(),
        ),
      ],
      deletes: const [],
    );
  }

  /// Удаляет локацию целиком: все файлы пакета + запись в манифесте
  /// региона + id из Dart-каталога.
  Future<void> deleteLocation({
    required String regionId,
    required String locationId,
  }) async {

    final prefix = 'content/$regionId/$locationId/';

    final files = await _service.listTreeFiles(prefix);

    final regionRaw = await _requireFile(_regionManifestPath(regionId));

    final catalogRaw = await _requireFile(kRegionCatalogPath);

    // Точки локации до удаления: их строки в БД чистим поимённо.
    final poiIds = [
      for (final poi in parsePoiList(await _requireFile(_poiJsonPath(locationId))))
        if (poi['id'] is String) poi['id'] as String,
    ];

    await _service.commitChanges(
      message: 'Админка: удалена локация $locationId',
      files: [
        GhCommitFile(
          path: _regionManifestPath(regionId),
          content: removeLocationFromRegionManifest(regionRaw, locationId),
        ),
        GhCommitFile(
          path: kRegionCatalogPath,
          content: removeLocationIdFromCatalog(catalogRaw, locationId),
        ),
      ],
      deletes: files,
    );

    for (final poiId in poiIds) {
      await _deletePoiContent(locationId, poiId);
    }
  }

  // --- точки (POI) ---

  /// Создаёт точку: запись в poi.json + стартовый текстовый файл.
  /// Возвращает созданный id (`poi-NN`).
  Future<String> createPoi({
    required String locationId,
    required NewPoiInput input,
  }) async {

    final path = _poiJsonPath(locationId);

    final raw = await _requireFile(path);

    // Инвариант нумерации: id пронумерованной точки == number
    // (страж content_poi_numbering_test). Поэтому при явном номере
    // id выводится из него, а не из «следующего свободного» —
    // иначе poi-03 получал бы number 2.
    final id = input.number != null
        ? poiIdForNumber(input.number!)
        : poiIdForNumber(nextPoiIdNumber(raw));

    if (input.number != null) {
      final clash = parsePoiList(raw).any(
        (poi) =>
            poi['id'] == id ||
            (poi['number'] as num?)?.toInt() == input.number,
      );

      if (clash) {
        throw AdminUserException(AdminErrorCode.numberTaken, params: {'number': '${input.number}', 'id': id});
      }
    }

    final poi = buildNewPoi(
      id: id,
      title: input.title,
      latitude: input.latitude,
      longitude: input.longitude,
      radius: input.radius,
      category: input.category,
      number: input.number,
    );

    // TASK G (01.12.2026): текстовый файл точки в git НЕ пишем —
    // content/*/*/text/ удалён, статья живёт в content_meta БД
    // (пишется ниже через putArticle). В коммит идут только метаданные.
    await _service.commitChanges(
      message: 'Админка: новая точка $id (${input.title})',
      files: [
        GhCommitFile(path: path, content: addPoiToJson(raw, poi)),
      ],
      deletes: const [],
    );

    // Тексты новой точки — в БД (единственный источник правды).
    await _createPoiContent(locationId, id, input.title);
    // Стартовая статья новой точки — в БД на ВЫБРАННОМ языке: без неё
    // редактор показывает «статьи нет в БД» вместо поля для правки.
    final contentDb = _contentDb;

    if (contentDb != null && contentDb.isAvailable) {
      await contentDb.putArticle(
        locationId,
        id,
        _lang,
        title: input.title,
        text: newPoiTextContent(input.title),
      );
    }

    return id;
  }

  /// Метаданные точки для диалога редактирования.
  Future<PoiMetaInput> loadPoiMeta({
    required String locationId,
    required String poiId,
  }) async {

    final raw = await _requireFile(_poiJsonPath(locationId));

    final record = poiRecordFromJson(raw, poiId);

    if (record == null) {
      throw AdminUserException(AdminErrorCode.poiNotFound, params: {'poiId': poiId});
    }

    return PoiMetaInput(
      title: record['title'] as String? ?? poiId,
      latitude: (record['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (record['longitude'] as num?)?.toDouble() ?? 0,
      radius: (record['radius'] as num?)?.toDouble(),
      category: record['category'] as String?,
      number: (record['number'] as num?)?.toInt(),
    );
  }

  /// Обновляет метаданные точки. При смене названия переименовывает
  /// и текстовый файл (`NN - …md`).
  Future<void> updatePoiMeta({
    required String locationId,
    required String poiId,
    required PoiMetaInput input,
  }) async {

    final path = _poiJsonPath(locationId);

    final raw = await _requireFile(path);

    final record = poiRecordFromJson(raw, poiId);

    if (record == null) {
      throw AdminUserException(AdminErrorCode.poiNotFound, params: {'poiId': poiId});
    }

    final fields = <String, Object?>{
      'title': input.title,
      'latitude': input.latitude,
      'longitude': input.longitude,
      'radius': input.radius,
      'category': input.category,
      'number': input.number,
    };

    final files = <GhCommitFile>[
      GhCommitFile(path: path, content: updatePoiJsonFields(raw, poiId, fields)),
    ];

    // TASK G (01.12.2026): текстового файла нет — переименовывать нечего,
    // статья живёт в БД и при смене названия не теряется.
    final deletes = <String>[];

    final oldTitle = record['title'] as String?;

    await _service.commitChanges(
      message: 'Админка: правка метаданных $poiId',
      files: files,
      deletes: deletes,
    );

    // Название точки в БД — того же выбранного языка: poi.json несёт
    // структурный фолбэк, читатель и оглавление берут title из БД.
    final contentDb = _contentDb;

    if (contentDb != null &&
        contentDb.isAvailable &&
        oldTitle != null &&
        oldTitle != input.title) {
      await contentDb.putArticle(
        locationId,
        poiId,
        _lang,
        title: input.title,
      );
    }
  }

  /// Удаляет точку: запись из poi.json + её файлы (текст по папочному
  /// номеру, аудио/фото по id в пути).
  Future<void> deletePoi({
    required String locationId,
    required String poiId,
  }) async {

    final path = _poiJsonPath(locationId);

    final raw = await _requireFile(path);

    final folderNumber = folderNumberOfPoi(raw, poiId);

    final prefix = '${locationAssetBase(locationId)}/';

    final allFiles = await _service.listTreeFiles(prefix);

    final numPrefix = folderNumber > 0
        ? '${folderNumber.toString().padLeft(2, '0')} - '
        : null;

    bool isPoiFile(String file) {
      if (!file.startsWith(prefix)) {
        return false;
      }

      if (file.contains('/$poiId/') || file.contains('/$poiId.')) {
        return true;
      }

      // Текст/аудио — по имени «NN - …» (у части локаций, напр.
      // bay, и аудио названо папочным номером, а не id — P2 аудита).
      if (numPrefix != null &&
          (file.contains('/text/') || file.contains('/audio/')) &&
          file.substring(file.lastIndexOf('/') + 1).startsWith(numPrefix)) {
        return true;
      }

      return false;
    }

    final deletes = allFiles.where(isPoiFile).toList();

    final newRaw = removePoiFromJson(raw, poiId);

    final files = <GhCommitFile>[
      GhCommitFile(path: path, content: newRaw),
    ];

    // TASK G (01.12.2026): текстовых файлов нет — перенумеровывать нечего,
    // папочный номер остался только нумерацией манифеста озвучки.

    await _service.commitChanges(
      message: 'Админка: удалена точка $poiId',
      files: files,
      deletes: deletes,
    );

    // Вместе с точкой уходят её строки в БД: статья, предложения и
    // выделения (сироты всплывали бы в чужих сверках).
    await _deletePoiContent(locationId, poiId);
  }
}
