import 'package:flutter/foundation.dart';

/// Тип записи поискового индекса (A10.2, 8-й проход).
enum SearchEntryKind { location, trail, poi }

/// Запись лёгкого поискового индекса локации
/// (`content/<регион>/<локация>/search_index.json`, собирает
/// `tool/build_search_index.py`).
///
/// Поиск читает эти компактные индексы вместо подписки на
/// poisFamily/trailsFamily всех локаций — на native прежняя схема
/// запускала холодный сидинг всех 9 пакетов при первом запросе.
///
/// TASK SEARCH-INDEX-NO-TEXTS: у записи ТОЧКИ в индексе нет ни названия,
/// ни описания — тексты точек живут только в БД и приходят из ответа
/// контента локации (`applyDbTextsToSearchEntries`). Поэтому [title] и
/// [desc] nullable: у poi-записей индекса они null, у локаций и маршрутов
/// [title] — имя каталога из `content_meta.name`.
@immutable
class SearchIndexEntry {
  const SearchIndexEntry({
    required this.kind,
    required this.locationId,
    required this.id,
    required this.subtitle,
    this.title,
    this.number,
    this.category,
    this.lat,
    this.lng,
    this.desc,
  });

  final SearchEntryKind kind;

  /// Локация записи (файл индекса = локация).
  final String locationId;

  final String id;

  /// Имя каталога (локация/маршрут) или название точки из БД.
  final String? title;

  /// Путь «регион · локация» для строк результатов.
  final String subtitle;

  /// Номер маршрутной точки (label «N. Название»).
  final int? number;

  final String? category;

  /// Координаты (для «Рядом со мной» и дистанции, B6).
  final double? lat;

  final double? lng;

  /// Короткий фрагмент описания из БД (совпадения «по метаданным»).
  final String? desc;

  /// Отображаемый заголовок: у маршрутных точек — с номером.
  String get displayTitle {
    final name = title ?? '';
    return number != null ? '$number. $name' : name;
  }

  /// Копия с заменой локализуемых полей (языковой пак: title/subtitle/desc).
  SearchIndexEntry copyWith({String? title, String? subtitle, String? desc}) {
    return SearchIndexEntry(
      kind: kind,
      locationId: locationId,
      id: id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      number: number,
      category: category,
      lat: lat,
      lng: lng,
      desc: desc ?? this.desc,
    );
  }

  factory SearchIndexEntry.fromJson(
    String locationId,
    Map<String, dynamic> json,
  ) {
    return SearchIndexEntry(
      kind: switch (json['kind']) {
        'location' => SearchEntryKind.location,
        'trail' => SearchEntryKind.trail,
        _ => SearchEntryKind.poi,
      },
      locationId: locationId,
      id: json['id'] as String,
      // Название есть только у локаций/маршрутов (имена каталога); у точки
      // поля в индексе нет — текст приходит из БД.
      title: json['title'] as String?,
      subtitle: json['subtitle'] as String? ?? '',
      number: (json['number'] as num?)?.toInt(),
      category: json['category'] as String?,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      desc: json['desc'] as String?,
    );
  }
}