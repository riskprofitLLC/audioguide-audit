/// Базовые контракты хранилища байтов скачанных языковых паков.
///
/// Чистый Dart — общий для native (файлы, lang_pack_storage_io.dart) и
/// web (Cache API, lang_pack_storage_cache_api.dart) реализаций.
library;

import 'dart:typed_data';


/// Ошибка локального хранилища пака (Cache API / диск): сеть была, но
/// байты сохранить/прочитать не удалось (квота, недоступный Cache API
/// на http origin, сбой записи). НЕ сетевая ошибка — UI показывает
/// «не удалось сохранить языковой пакет на этом устройстве», а не
/// «проверьте соединение».
class PackStorageException implements Exception {
  const PackStorageException(this.message, [this.cause]);

  final String message;

  final Object? cause;

  @override
  String toString() => 'PackStorageException: $message';
}


/// Хранилище языковых паков.
abstract class LangPackStorage {

  /// Байты файла пакета или null, если не скачан.
  Future<Uint8List?> read(String locale, String relPath);


  Future<void> write(String locale, String relPath, Uint8List bytes);


  Future<void> clear(String locale);
}


/// Опциональная атомарная реализация коммита staging → основной кеш (S3).
///
/// Сервис проверяет `storage is PackStorageCommitter`: если реализация есть —
/// один атомарный своп (native: rename каталогов, web: копия записей кеша);
/// если нет (фейки в тестах) — дефолтное покомпонентное копирование через
/// read/write/clear в сервисе. Не член [LangPackStorage], чтобы фейки
/// `implements LangPackStorage` не ломались.
abstract class PackStorageCommitter {

  Future<void> commit(
    String stagingLocale,
    String locale,
    List<String> relPaths,
  );
}
