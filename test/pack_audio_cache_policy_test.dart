// N8: чистая LRU-политика кеша аудио пака и purge-предикат по локали.

import 'package:flutter_test/flutter_test.dart';
import 'package:island_guide/features/audio/services/pack_audio_cache.dart';


PackAudioCacheEntry entry(String url, int size, int lastAccess) =>
    PackAudioCacheEntry(url: url, sizeBytes: size, lastAccessMs: lastAccess);


void main() {
  group('urlsToEvictForCap', () {
    test('в пределах потолка — ничего удалять не надо', () {
      final entries = [entry('a', 100, 1), entry('b', 200, 2)];
      expect(urlsToEvictForCap(entries, 300), isEmpty);
      expect(urlsToEvictForCap(entries, 1000), isEmpty);
    });

    test('превышение: удаляем по возрастанию lastAccess, пока не влезем', () {
      final entries = [
        entry('old', 100, 1),
        entry('mid', 100, 2),
        entry('new', 100, 3),
      ];
      // total=300, cap=150 → удалить old+mid (200), останется 100 <= 150.
      expect(urlsToEvictForCap(entries, 150), ['old', 'mid']);
    });

    test('одной записи достаточно, если она одна перевешивает', () {
      final entries = [entry('big', 500, 1), entry('small', 10, 2)];
      expect(urlsToEvictForCap(entries, 100), ['big']);
    });

    test('свежезаписанная запись (макс lastAccess) не удаляется первой', () {
      final entries = [entry('a', 60, 1), entry('b', 60, 2), entry('fresh', 60, 99)];
      // total=180, cap=120 → удалить одну самую старую (a).
      expect(urlsToEvictForCap(entries, 120), ['a']);
    });

    test('пустой список — пустой результат', () {
      expect(urlsToEvictForCap(const [], 0), isEmpty);
    });

    test('N-F3: protectUrl исключается из кандидатов даже при равных lastAccess', () {
      // Все записи в одной миллисекунде — порядок сортировки не определён;
      // свежезаписанный файл защищён явно.
      final entries = [
        entry('fresh', 60, 7),
        entry('a', 60, 7),
        entry('b', 60, 7),
      ];
      // total=180, cap=120 → без protect удалили бы одну из трёх (любую);
      // с protect 'fresh' удаляется следующая по порядку после неё.
      final evict = urlsToEvictForCap(entries, 120, protectUrl: 'fresh');
      expect(evict, isNot(contains('fresh')));
      expect(evict, hasLength(1));
    });

    test('N-F3: protectUrl единственный, кто влезает в потолок — удалять нечего', () {
      final entries = [entry('fresh', 60, 1), entry('old', 60, 1)];
      // total=120, cap=100: без protect удалили бы одну; fresh защищена,
      // удаляется old — total станет 60 <= 100.
      expect(urlsToEvictForCap(entries, 100, protectUrl: 'fresh'), ['old']);
    });
  });

  group('urlBelongsToPackLocale', () {
    test('URL audio-store с сегментом локали пака — принадлежит', () {
      expect(
        urlBelongsToPackLocale(
          'https://ednar.duckdns.org/audioguide/audio-store/en-US/fethiye/gemiler/no-way/poi-01/001.mp3',
          'en-US',
        ),
        isTrue,
      );
    });

    test('чужая локаль пака — не принадлежит', () {
      expect(
        urlBelongsToPackLocale(
          'https://ednar.duckdns.org/audioguide/audio-store/en-US/fethiye/gemiler/001.mp3',
          'ru-RU',
        ),
        isFalse,
      );
    });

    test('локаль как часть другого сегмента (en-USX) — не совпадение', () {
      expect(
        urlBelongsToPackLocale(
          'https://h/audio-store/en-USX/fethiye/001.mp3',
          'en-US',
        ),
        isFalse,
      );
    });

    test('битый URL — фолбэк по подстроке, без исключения', () {
      expect(urlBelongsToPackLocale('http://[', 'en-US'), isFalse);
      expect(urlBelongsToPackLocale('http://[/en-US/x', 'en-US'), isTrue);
    });
  });
}
