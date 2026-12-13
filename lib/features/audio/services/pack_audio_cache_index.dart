/// In-memory индекс кеша аудио пака (N8): url → {size, lastAccess}.
///
/// Чистый Dart — общий для io (index.json рядом с mp3) и Cache API
/// (запись-индекс внутри кеша). LRU-политика — [urlsToEvictForCap] в
/// pack_audio_cache.dart.
library;

import 'pack_audio_cache.dart';


/// Часы для тестов.
typedef NowMs = int Function();


final class PackAudioCacheIndex {

  PackAudioCacheIndex({NowMs? nowMs})
      : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);


  final NowMs _nowMs;

  final Map<String, PackAudioCacheEntry> _byUrl = {};


  factory PackAudioCacheIndex.fromJson(Map<String, dynamic> json, {NowMs? nowMs}) {
    final index = PackAudioCacheIndex(nowMs: nowMs);
    for (final e in json.entries) {
      final v = e.value;
      // Служебные ключи (_tombstones/_clearedAt) — не записи кеша.
      if (e.key.startsWith('_')) {
        if (e.key == '_clearedAt' && v is num) {
          index._clearedAt = v.toInt();
        } else if (e.key == '_tombstones' && v is Map) {
          for (final t in v.entries) {
            if (t.value is num) {
              index._tombstones[t.key as String] = (t.value as num).toInt();
            }
          }
        }
        continue;
      }
      if (v is! Map) continue;
      final size = v['size'];
      final lastAccess = v['lastAccess'];
      if (size is! num || lastAccess is! num) continue;
      index._byUrl[e.key] = PackAudioCacheEntry(
        url: e.key,
        sizeBytes: size.toInt(),
        lastAccessMs: lastAccess.toInt(),
      );
    }
    // N7-A4: записи, перекрытые tombstones (битый/чужой снимок), не
    // загружаем — инвариант: в памяти нет удалённых записей.
    index._byUrl.removeWhere((url, e) => index._isTombstoned(url, e.lastAccessMs));
    return index;
  }


  Map<String, dynamic> toJson() => {
        for (final e in _byUrl.values)
          e.url: {'size': e.sizeBytes, 'lastAccess': e.lastAccessMs},
        if (_tombstones.isNotEmpty)
          '_tombstones': {
            for (final t in _tombstones.entries) t.key: t.value,
          },
        if (_clearedAt != null) '_clearedAt': _clearedAt,
      };


  /// N7-A4: tombstones удалений — url → момент удаления (мс). Union-only
  /// мерж их не видел, и удаление/выселение другим инстансом «воскресало"
  /// при чужом отложенном save.
  final Map<String, int> _tombstones = {};


  /// N7-A4: момент последнего clear() — все записи со старым lastAccess
  /// считаются удалёнными.
  int? _clearedAt;


  /// Запись только что скачанного файла: размер и свежий lastAccess.
  /// Новая запись снимает tombstone — повторная скачка после удаления
  /// должна победить.
  void recordWrite(String url, int sizeBytes) {
    _tombstones.remove(url);
    _byUrl[url] = PackAudioCacheEntry(
      url: url,
      sizeBytes: sizeBytes,
      lastAccessMs: _nowMs(),
    );
  }


  /// Чтение из кеша обновляет LRU-метку.
  void touch(String url) {
    final e = _byUrl[url];
    if (e != null) {
      _byUrl[url] = PackAudioCacheEntry(
        url: url,
        sizeBytes: e.sizeBytes,
        lastAccessMs: _nowMs(),
      );
    }
  }


  /// F1 (аудит 6): слияние с индексом другого инстанса хранилища —
  /// union по URL, при конфликте побеждает запись с большим
  /// [PackAudioCacheEntry.lastAccessMs]. Нужно перед сохранением
  /// снимка: иначе запись, сделанная другой вкладкой/процессом после
  /// загрузки нашего снимка, затирается при нашем save.
  ///
  /// N7-A4: томбстоны (удаления и clear) тоже мержатся и побеждают над
  /// записями со старым lastAccess — иначе чужой отложенный save
  /// «воскрешает» удалённое и отменяет clearAll/purge.
  void mergeFrom(PackAudioCacheIndex other) {
    for (final t in other._tombstones.entries) {
      final cur = _tombstones[t.key];
      if (cur == null || t.value > cur) {
        _tombstones[t.key] = t.value;
      }
    }
    final otherCleared = other._clearedAt;
    if (otherCleared != null &&
        (_clearedAt == null || otherCleared > _clearedAt!)) {
      _clearedAt = otherCleared;
    }
    // Свои записи, перекрытые (чужими) томбстонами, удаляем.
    _byUrl.removeWhere((url, e) => _isTombstoned(url, e.lastAccessMs));
    for (final e in other._byUrl.values) {
      if (_isTombstoned(e.url, e.lastAccessMs)) continue;
      final cur = _byUrl[e.url];
      if (cur == null || e.lastAccessMs > cur.lastAccessMs) {
        _byUrl[e.url] = e;
      }
    }
  }


  /// N7-A4: запись удалена томбстоном (delete или clear) — удаление
  /// побеждает при равных миллисекундах.
  bool _isTombstoned(String url, int lastAccessMs) {
    final tomb = _tombstones[url];
    if (tomb != null && lastAccessMs <= tomb) return true;
    final cleared = _clearedAt;
    if (cleared != null && lastAccessMs <= cleared) return true;
    return false;
  }


  List<PackAudioCacheEntry> entries() => _byUrl.values.toList();


  PackAudioCacheEntry? entryOf(String url) => _byUrl[url];


  /// N7-A4: удаление записывает tombstone (а не просто стирает запись) —
  /// он уйдёт на диск при save и переживёт чужой merge-on-save.
  void remove(String url) {
    _byUrl.remove(url);
    _tombstones[url] = _nowMs();
  }


  /// N7-A4: clear помечает весь индекс tombstone'ом (_clearedAt).
  void clear() {
    _byUrl.clear();
    _clearedAt = _nowMs();
  }


  /// N7-A4 (тесты): tombstone удаления по url или null.
  int? tombstoneOf(String url) => _tombstones[url];


  /// N7-A4 (тесты): метка последнего clear() или null.
  int? get clearedAtMs => _clearedAt;
}
