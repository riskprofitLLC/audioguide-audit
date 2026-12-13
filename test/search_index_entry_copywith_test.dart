import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/search/models/search_index_entry.dart';

/// copyWith языкового пака: поля заменяются только когда переданы,
/// остальные (kind/id/координаты/номер) сохраняются.
void main() {
  SearchIndexEntry entry() => const SearchIndexEntry(
    kind: SearchEntryKind.poi,
    locationId: 'gemiler',
    id: 'poi-02',
    title: 'Бандловый заголовок',
    subtitle: 'Бандловый подзаголовок',
    number: 2,
    category: 'bay',
    lat: 36.6,
    lng: 29.1,
    desc: 'фрагмент',
  );

  test('все поля null — копия равна оригиналу', () {
    final e = entry();
    final c = e.copyWith();
    expect(c.title, e.title);
    expect(c.subtitle, e.subtitle);
    expect(c.desc, e.desc);
    expect(c.id, e.id);
    expect(c.kind, e.kind);
    expect(c.number, e.number);
    expect(c.lat, e.lat);
  });

  test('заменяются только переданные поля', () {
    final c = entry().copyWith(title: 'Пакетный заголовок');
    expect(c.title, 'Пакетный заголовок');
    expect(c.subtitle, 'Бандловый подзаголовок');
    expect(c.desc, 'фрагмент');
  });

  test('displayTitle добавляет номер маршрутной точки', () {
    expect(entry().displayTitle, '2. Бандловый заголовок');
    final off = entry().copyWith();
    expect(
      const SearchIndexEntry(
        kind: SearchEntryKind.poi,
        locationId: 'bay',
        id: 'poi-05',
        title: 'Вне маршрута',
        subtitle: 'Залив Фетхие · Залив',
      ).displayTitle,
      'Вне маршрута',
    );
    expect(off.displayTitle, contains('Бандловый'));
  });
}
