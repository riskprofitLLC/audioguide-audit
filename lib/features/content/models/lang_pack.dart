/// Модели скачиваемого языкового контент-пака
/// (`/packs/<locale>/manifest.json` + файлы локаций, см. tool/build_lang_pack.py).
library;

/// Один аудиофайл предложения из audio-store (URL относительно хоста).
class PackAudioFile {

  const PackAudioFile({
    required this.n,
    required this.url,
    required this.durationMs,
  });


  /// Номер предложения (как в имени файла `NNN.mp3`).
  final int n;


  /// URL файла в audio-store (может быть относительным — резолвится
  /// относительно хоста приложения).
  final String url;


  final int durationMs;


  factory PackAudioFile.fromJson(Map<String, dynamic> json) {
    return PackAudioFile(
      n: (json['n'] as num).toInt(),
      url: json['url'] as String,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }


  /// L9 аудита: одна битая запись не должна ронять весь пак —
  /// невалидная запись пропускается (null), а не бросает исключение
  /// внутри провайдера (вся локация уходила бы в error-state).
  static PackAudioFile? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final n = raw['n'];
    final url = raw['url'];
    if (n is! num || url is! String || url.isEmpty) return null;
    final durationMs = raw['durationMs'];
    return PackAudioFile(
      n: n.toInt(),
      url: url,
      durationMs: durationMs is num ? durationMs.toInt() : 0,
    );
  }
}


/// Запись точки (POI) из пакета: локализуемые поля поверх бандла
/// (координаты/фото/категории остаются из bundled poi.json).
class PackPoiEntry {

  const PackPoiEntry({
    required this.id,
    this.title,
    this.description,
    this.text,
    this.audio,
    this.audioSentences,
    this.audioMs,
    this.audioFiles = const [],
  });


  final String id;


  final String? title;


  /// Короткое описание (как `description` в poi.json бандла).
  final String? description;


  /// Полная статья целиком (в бандле — отдельные `text/NN - *.md`).
  final String? text;


  /// Логический путь трека в формате бандла (`way/poi-01.mp3`) —
  /// используется как идентификатор трека плеером.
  final String? audio;


  final int? audioSentences;


  final int? audioMs;


  final List<PackAudioFile> audioFiles;


  factory PackPoiEntry.fromJson(Map<String, dynamic> json) {
    return PackPoiEntry(
      id: json['id'] as String,
      title: json['title'] as String?,
      description: json['description'] as String?,
      text: json['text'] as String?,
      audio: json['audio'] as String?,
      audioSentences: (json['audioSentences'] as num?)?.toInt(),
      audioMs: (json['audioMs'] as num?)?.toInt(),
      audioFiles:
          (json['audioFiles'] as List<dynamic>?)
              ?.map(PackAudioFile.tryFromJson)
              .whereType<PackAudioFile>()
              .toList() ??
          const [],
    );
  }
}


/// Файл одной локации внутри пакета (запись в манифесте).
class LangPackLocation {

  const LangPackLocation({
    required this.file,
    required this.sha256,
    required this.pois,
    required this.sentences,
    required this.audioFiles,
    this.sizeBytes,
  });


  /// Относительный путь файла в пакете (`<region>/<island>/poi.json`).
  final String file;


  /// sha256 байтов файла — проверяется при скачке.
  final String sha256;


  final int pois;


  final int sentences;


  final int audioFiles;


  /// Размер файла в байтах (M2: байтовый прогресс скачки). null у пакетов,
  /// собранных до появления поля — тогда прогресс фолбэкится на число файлов.
  final int? sizeBytes;


  factory LangPackLocation.fromJson(Map<String, dynamic> json) {
    return LangPackLocation(
      file: json['file'] as String,
      sha256: json['sha256'] as String,
      pois: (json['pois'] as num?)?.toInt() ?? 0,
      sentences: (json['sentences'] as num?)?.toInt() ?? 0,
      audioFiles: (json['audioFiles'] as num?)?.toInt() ?? 0,
      sizeBytes: (json['size'] as num?)?.toInt(),
    );
  }
}


/// Переводимые названия из манифеста пакета:
/// регионы/локации по id, маршруты по ключу `<island>/<trailId>`.
class LangPackMeta {

  const LangPackMeta({
    this.regions = const {},
    this.locations = const {},
    this.trails = const {},
  });


  final Map<String, String> regions;


  final Map<String, String> locations;


  final Map<String, String> trails;


  factory LangPackMeta.fromJson(Map<String, dynamic> json) {
    Map<String, String> names(dynamic raw) {
      final map = raw is Map ? raw : const <String, dynamic>{};
      return map.map((k, v) => MapEntry(k as String, v as String));
    }

    return LangPackMeta(
      regions: names(json['regions']),
      locations: names(json['locations']),
      trails: names(json['trails']),
    );
  }
}


/// Манифест языкового пакета (`packs/<locale>/manifest.json`).
class LangPackManifest {

  const LangPackManifest({
    required this.format,
    required this.locale,
    required this.digest,
    required this.meta,
    required this.locations,
  });


  final int format;


  /// Локаль пакета ('en-US').
  final String locale;


  /// sha256 канонического манифеста (без самого поля digest) —
  /// идентификатор версии пакета.
  final String digest;


  final LangPackMeta meta;


  /// Локации пакета: islandId → файл.
  final Map<String, LangPackLocation> locations;


  factory LangPackManifest.fromJson(Map<String, dynamic> json) {
    return LangPackManifest(
      format: (json['format'] as num?)?.toInt() ?? 1,
      locale: json['locale'] as String,
      digest: json['digest'] as String? ?? '',
      meta: LangPackMeta.fromJson(
        (json['meta'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      locations:
          ((json['locations'] as Map?) ?? const {})
              .map(
                (k, v) => MapEntry(
                  k as String,
                  LangPackLocation.fromJson((v as Map).cast<String, dynamic>()),
                ),
              ),
    );
  }
}


/// Исключение несовпадения sha256 файла пакета с манифестом.
class LangPackDigestException implements Exception {

  const LangPackDigestException(this.file);


  final String file;


  @override
  String toString() => 'LangPackDigestException: sha256 не совпал для $file';
}
