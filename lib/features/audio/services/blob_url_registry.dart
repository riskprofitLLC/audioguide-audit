/// Реестр blob URL (N10): каждый выданный URL освобождается РОВНО ОДИН
/// раз и никогда — пока «в использовании».
///
/// Чистый Dart: создание/освобождение — колбэки [create]/[revoke]
/// (на web — URL.createObjectURL/revokeObjectURL). Контракт:
/// - acquire одного и того же ключа возвращает существующий blob URL
///   без revoke — повторная загрузка того же файла не роняет играющий;
/// - acquire другого ключа освобождает прежний (вызывающий сразу
///   подменяет источник плеера — прежний больше не в использовании);
/// - каждый созданный URL проходит через [revoke] ровно один раз
///   (множество _revoked), включая release/releaseAll.
library;


final class BlobUrlRegistry {

  BlobUrlRegistry({
    required this.create,
    required this.revoke,
  });


  /// bytes → blob URL (создание).
  final String Function(List<int> bytes) create;


  /// blob URL → освобождение.
  final void Function(String url) revoke;


  final Map<String, String> _blobs = {};


  final Set<String> _revoked = {};


  /// Выдаёт blob URL для [key]: существующий (без revoke) или новый.
  /// При новом ключе прежний blob (если был) освобождается — он больше
  /// не в использовании, т.к. источник плеера сейчас подменяется.
  String acquire(String key, List<int> bytes) {
    final existing = _blobs[key];
    if (existing != null) return existing;
    // Ключ сменился: все остальные blob больше не активны.
    for (final entry in Map.of(_blobs).entries) {
      _blobs.remove(entry.key);
      _revokeOnce(entry.value);
    }
    final url = create(bytes);
    _blobs[key] = url;
    return url;
  }


  /// Освобождает blob для [key] (ровно один раз). Для неизвестного
  /// ключа — no-op.
  void release(String key) {
    final url = _blobs.remove(key);
    if (url != null) {
      _revokeOnce(url);
    }
  }


  /// Освобождает все живые blob URL (ровно по одному разу).
  void releaseAll() {
    for (final entry in Map.of(_blobs).entries) {
      _blobs.remove(entry.key);
      _revokeOnce(entry.value);
    }
  }


  void _revokeOnce(String url) {
    if (_revoked.add(url)) {
      revoke(url);
    }
  }


  /// Число живых (не освобождённых) blob URL — для тестов/диагностики.
  int get liveCount => _blobs.length;
}
