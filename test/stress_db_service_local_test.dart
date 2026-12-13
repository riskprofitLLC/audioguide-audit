// UnavailableStressDbService (локальный режим без прокси):
// чтение пустое, запись — AdminUserException(stressDbUnavailable); StressPlace.toString/key.

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/admin/services/admin_user_exception.dart';
import 'package:island_guide/features/admin/services/rich_text_model.dart';
import 'package:island_guide/features/admin/services/stress_db_service.dart';

void main() {
  const service = UnavailableStressDbService();

  test('isAvailable false', () {
    expect(service.isAvailable, isFalse);
  });

  test('fetchPlaces — пустой список', () async {
    expect(await service.fetchPlaces('fethiye', 'gemiler/poi-01', 'ru-RU'), isEmpty);
  });

  test('upsertPlace — AdminUserException(stressDbUnavailable)', () {
    final place = const StressPlace(
      word: 'остров',
      island: 'fethiye',
      poi: 'gemiler/poi-01',
      sentence: 2,
      color: StressColor.red,
      letter: 'о',
    );
    expect(
      () => service.upsertPlace(place),
      throwsA(predicate((e) => e is AdminUserException && e.code == AdminErrorCode.stressDbUnavailable)),
    );
  });

  test('deletePlace — AdminUserException(stressDbUnavailable)', () {
    final place = const StressPlace(
      word: 'остров',
      island: 'fethiye',
      poi: 'gemiler/poi-01',
      sentence: 2,
      color: StressColor.red,
    );
    expect(
      () => service.deletePlace(place),
      throwsA(predicate((e) => e is AdminUserException && e.code == AdminErrorCode.stressDbUnavailable)),
    );
  });

  group('StressPlace', () {
    StressPlace place({String word = 'остров', StressColor color = StressColor.red, String? letter}) =>
        StressPlace(
          word: word,
          island: 'fethiye',
          poi: 'gemiler/poi-01',
          sentence: 2,
          color: color,
          letter: letter,
        );

    test('key = island/poi#word#sentence#color', () {
      expect(place().key, 'fethiye/gemiler/poi-01#остров#2#red');
      expect(place(color: StressColor.blue).key, endsWith('#blue'));
    });

    test('toString содержит key и букву', () {
      expect(place(letter: 'о').toString(), contains('остров'));
      expect(place(letter: 'о').toString(), contains('letter: о'));
    });

    test('== по key и letter', () {
      expect(place(letter: 'о'), place(letter: 'о'));
      expect(place(letter: 'о'), isNot(place(letter: 'а')));
      expect(place(), isNot(place(word: 'море')));
    });
  });
}
