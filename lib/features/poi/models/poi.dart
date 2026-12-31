/// Точка интереса (POI).
///
/// Содержит координаты, описание, фото и аудио.
library;

import '../../audio/services/audio_url.dart';
import '../../content/models/lang_pack.dart';
import '../../content/models/region_catalog.dart';

class Poi {


  const Poi({
    required this.id,
    required this.title,
    required this.latitude,
    required this.longitude,
    this.radius,
    this.description,
    this.audioPath,
    this.audioMs,
    this.wave,
    this.audioSentences,
    this.audioFileUrls,
    this.audioFileDurationsMs,
    this.videoPath,
    this.imagePaths = const [],
    this.trailIds = const [],
    this.category,
    this.number,
  });



  final String id;


  /// Название точки.
  ///
  /// Единственный источник заголовков — БД (`content_meta.title`
  /// выбранного языка): в бандле и в языковом паке названий нет
  /// (решение владельца). null — записи на этом языке в БД нет,
  /// UI показывает честное состояние через [poiTitleForUi].
  final String? title;


  final double latitude;


  final double longitude;


  /// Радиус срабатывания голосового гида (метры).
  final double? radius;


  final String? description;


  final String? audioPath;


  /// Длительность аудио в миллисекундах из poi.json (A8, 8-й
  /// проход). Пишет tool/generate_audio.py (--durations-only
  /// тоже). Плеер показывает длительность сразу, не грузя весь
  /// mp3 через rootBundle ради одной цифры; на web это была
  /// двойная загрузка вместе с плеером.
  final int? audioMs;


  /// Огибающая громкости аудио — base64, 80 значений 0–255
  /// (RMS по окнам, нормирован на пик). Плеер рисует реальную
  /// волну; null/битая строка — декоративный фолбэк (B5).
  final String? wave;

  /// Число предложений посегментной озвучки (папка
  /// `audio/<way|no-way>/<id>/NNN.mp3`). null — точка озвучена
  /// единым файлом, как раньше.
  final int? audioSentences;


  /// URL файлов-предложений из скачанного языкового пакета
  /// (audio-store). Когда заданы — [sentenceAssetPaths] отдаёт их
  /// вместо ассетных путей, и плеер играет удалённые файлы.
  final List<String>? audioFileUrls;


  /// Длительности тех же файлов-предложений из языкового пакета (мс,
  /// `PackAudioFile.durationMs`), параллельно [audioFileUrls]. M11: плеер
  /// берёт их вместо скачки файлов ради замера — трек качается по одному
  /// файлу при воспроизведении (N3).
  final List<int>? audioFileDurationsMs;


  /// Копия точки с подменёнными полями (null — оставить как есть).
  ///
  /// Нужно читательской части: контент из БД перекрывает название,
  /// описание и аудио, а структуру (координаты, фото, категорию)
  /// берёт из бандла — в БД её нет.
  Poi copyWith({
    String? title,
    String? description,
    String? audioPath,
    int? audioMs,
    int? audioSentences,
    List<String>? audioFileUrls,
    List<int>? audioFileDurationsMs,
    List<String>? imagePaths,
  }) {
    return Poi(
      id: id,
      title: title ?? this.title,
      latitude: latitude,
      longitude: longitude,
      radius: radius,
      description: description ?? this.description,
      audioPath: audioPath ?? this.audioPath,
      audioMs: audioMs ?? this.audioMs,
      wave: wave,
      audioSentences: audioSentences ?? this.audioSentences,
      audioFileUrls: audioFileUrls ?? this.audioFileUrls,
      audioFileDurationsMs:
          audioFileDurationsMs ?? this.audioFileDurationsMs,
      videoPath: videoPath,
      // Ссылки на фото приходят из БД (poi_images): в бандле их больше нет.
      imagePaths: imagePaths ?? this.imagePaths,
      trailIds: trailIds,
      category: category,
      number: number,
    );
  }

  /// Путь к видеофайлу точки (в `images/<id>/`), если есть.
  final String? videoPath;


  final List<String> imagePaths;


  /// Маршруты, в состав которых входит точка интереса.
  ///
  /// Пустой список означает, что достопримечательность
  /// пока не привязана ни к одному маршруту.
  final List<String> trailIds;


  /// Категория точки интереса для иконки на карте.
  ///
  /// Например: `church`, `lighthouse`, `museum`, `beach`.
  /// Используется картой для выбора icon-image маркера.
  final String? category;


  /// Порядковый номер достопримечательности для подписи на карте.
  ///
  /// Задаётся явно в `poi.json` (`"number": 3`). Если поле
  /// отсутствует у всех точек острова, используется порядок
  /// следования в `poi.json` (см. `map_widget.dart`).
  final int? number;


  /// Полный путь к аудио-ассету точки:
  /// `content/<регион>/<локация>/audio/<audioPath>`.
  ///
  /// Путь строится в одном месте, чтобы не разъезжались форматы
  /// при рефакторингах структуры контента (`way/no-way` и т.п.).
  String audioAssetPath(String islandId) {
    return '${locationAssetBase(islandId)}/audio/$audioPath';
  }


  /// Пути файлов-предложений трека (посегментная озвучка).
  ///
  /// Пусто, если точка озвучена единым файлом — тогда плеер
  /// работает по-прежнему, через [audioAssetPath].
  List<String> sentenceAssetPaths(String islandId) {
    // Языковой пак: играем файлы по URL из audio-store.
    if (audioFileUrls != null && audioFileUrls!.isNotEmpty) {
      return audioFileUrls!;
    }
    final count = audioSentences;
    if (count == null || count <= 0) return const [];
    final way = audioPath?.split('/').first ?? 'no-way';
    final base = '${locationAssetBase(islandId)}/audio/$way/$id';
    // Аудио в бандле не живёт (TASK A1): файлы отдаёт audio-store,
    // плеер качает их по требованию и кеширует на устройстве.
    // Под flutter test хелпер возвращает путь как есть.
    // Отпечаток содержимого для cache-busting: wave меняется при любой
    // переозвучке точки; audioMs — запасной вариант.
    final version = (wave != null && wave!.length >= 16)
        ? wave!.substring(0, 16)
        : audioMs?.toString();
    return List.generate(
      count,
      (i) => audioStoreUrlForBundlePath(
        '$base/${(i + 1).toString().padLeft(3, '0')}.mp3',
        version: version,
      ),
    );
  }


  /// Длительности предложений трека, параллельно [sentenceAssetPaths]
  /// (из языкового пакета; null для бандловых ассетов — их плеер замеряет
  /// локально из байтов). null-элементы — длительность неизвестна,
  /// замеряется лениво на первом seek.
  List<Duration?>? sentenceDurations(String islandId) {
    final urls = audioFileUrls;
    final durs = audioFileDurationsMs;
    if (urls == null || urls.isEmpty || durs == null) return null;
    return List.generate(
      urls.length,
      (i) => i < durs.length && durs[i] > 0
          ? Duration(milliseconds: durs[i])
          : null,
    );
  }


  /// Копия точки с локализованными полями из языкового пакета:
  /// title/description/аудио заменяются, идентификатор и координаты
  /// остаются прежними (audio — тот же логический путь, что в бандле).
  ///
  /// Защита от старого пака, собранного с багом сборщика (title падал
  /// в raw id): title, равный id, — не перевод, берём бандловый.
  Poi withPackEntry(PackPoiEntry entry) {
    final packTitle =
        entry.title != null && entry.title != id ? entry.title : null;
    return Poi(
      id: id,
      title: packTitle ?? title,
      latitude: latitude,
      longitude: longitude,
      radius: radius,
      description: entry.description ?? description,
      audioPath: entry.audio ?? audioPath,
      audioMs: entry.audioMs ?? audioMs,
      wave: wave,
      audioSentences: entry.audioSentences ?? audioSentences,
      audioFileUrls:
          entry.audioFiles.isNotEmpty
              ? entry.audioFiles.map((f) => f.url).toList()
              : null,
      audioFileDurationsMs:
          entry.audioFiles.isNotEmpty
              ? entry.audioFiles.map((f) => f.durationMs).toList()
              : null,
      videoPath: videoPath,
      imagePaths: imagePaths,
      trailIds: trailIds,
      category: category,
      number: number,
    );
  }



  factory Poi.fromJson(
    Map<String, dynamic> json,
  ) {

    final id = json['id'] as String?;
    final lat = json['latitude'] as num?;
    final lng = json['longitude'] as num?;

    if (id == null || id.isEmpty) {
      throw const FormatException('POI missing required field "id"');
    }
    if (lat == null || lng == null) {
      throw FormatException('POI "$id" missing required coordinates');
    }

    // Название из файла намеренно не читаем: заголовки живут только в БД.
    return Poi(
      id: id,
      title: null,
      latitude: lat.toDouble(),
      longitude: lng.toDouble(),
      radius:
          (json['radius'] as num?)?.toDouble(),
      description: json['description'] as String?,
      audioPath: json['audio'] as String?,
      audioMs: (json['audioMs'] as num?)?.toInt(),
      audioSentences: (json['audioSentences'] as num?)?.toInt(),
      audioFileUrls:
          (json['audioFileUrls'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList(),
      audioFileDurationsMs:
          (json['audioFileDurationsMs'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList(),
      wave: json['wave'] as String?,
      videoPath: json['video'] as String?,
      imagePaths:
          (json['images'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      trailIds:
          (json['trails'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      category: json['category'] as String?,
      number: (json['number'] as num?)?.toInt(),
    );
  }
}


/// Проверяет, что id POI в списке уникальны.
///
/// Дубликаты id приводят к PRIMARY KEY-конфликту в SQLite при сидинге
/// (`island_id, id`), а на web — к тихому неверному поведению карты,
/// избранного и нумерации папок (`poi_sort.folderNumberFor`).
/// Действительные данные проверяются при загрузке `poi.json`.
void validateUniquePoiIds(List<Poi> pois) {

  final seen = <String>{};

  for (final poi in pois) {

    if (!seen.add(poi.id)) {

      throw FormatException(
        'Дубликат id POI "${poi.id}" в poi.json',
      );
    }
  }
}
