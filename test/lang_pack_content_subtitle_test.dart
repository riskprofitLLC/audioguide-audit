// applyPackToSearchEntries: подстановка имён каталога и подзаголовка из
// манифеста языкового пака. Тексты точек пак не несёт вовсе
// (TASK SEARCH-INDEX-NO-TEXTS): название и описание приходят из БД.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/lang_pack.dart';
import 'package:island_guide/features/content/services/lang_pack_content.dart';
import 'package:island_guide/features/search/models/search_index_entry.dart';

void main() {
  // Запись точки индекса — без текстов: название/описание из БД.
  SearchIndexEntry poiEntry() => const SearchIndexEntry(
    kind: SearchEntryKind.poi,
    locationId: 'gemiler',
    id: 'poi-02',
    subtitle: 'Фетхие · Гемилер',
  );

  LangPackManifest manifest() => LangPackManifest.fromJson(const {
    'locale': 'en-US',
    'meta': {
      'locations': {'gemiler': 'Gemiler'},
      'trails': {'gemiler/trail-01': 'The Trail'},
    },
    'locations': <String, Object>{},
  });

  test('poi: пак не трогает название и описание — они из БД', () {
    final out = applyPackToSearchEntries(
      [poiEntry()],
      manifest(),
      {
        'gemiler': {
          'poi-02': const PackPoiEntry(id: 'poi-02', title: 'Packed title'),
        },
      },
    );
    // Текстов точек в паке нет — запись точки не меняется вовсе.
    expect(out.single.title, isNull);
    expect(out.single.desc, isNull);
  });

  test('poi нет в паке — запись без изменений', () {
    final out = applyPackToSearchEntries([poiEntry()], manifest(), {'gemiler': {}});
    expect(out.single.subtitle, 'Фетхие · Гемилер');
  });

  test('location: имя из meta.locations и регион из meta', () {
    final loc = const SearchIndexEntry(
      kind: SearchEntryKind.location,
      locationId: 'gemiler',
      id: 'gemiler',
      title: 'Гемилер',
      subtitle: 'Залив Фетхие · Гемилер',
    );
    final out = applyPackToSearchEntries([loc], manifest(), {});
    expect(out.single.title, 'Gemiler');
  });

  test('trail: имя из meta.trails', () {
    final trail = const SearchIndexEntry(
      kind: SearchEntryKind.trail,
      locationId: 'gemiler',
      id: 'trail-01',
      title: 'Маршрут',
      subtitle: 'Фетхие · Гемилер',
    );
    final out = applyPackToSearchEntries([trail], manifest(), {});
    expect(out.single.title, 'The Trail');
  });

  test('manifest null — записи без изменений', () {
    final out = applyPackToSearchEntries([poiEntry()], null, {});
    expect(out.single.subtitle, 'Фетхие · Гемилер');
  });
}
