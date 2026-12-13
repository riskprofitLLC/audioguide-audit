/// Хранилище байтов скачанных языковых паков.
///
/// Native — файлы в `getApplicationDocumentsDirectory()/lang_packs/<locale>/`,
/// web — Cache API (кеш `lang-pack-<locale>`). Как и DatabaseService,
/// выбор реализации — через conditional import.
library;

export 'lang_pack_storage_base.dart';
export 'lang_pack_storage_io.dart'
    if (dart.library.js_interop) 'lang_pack_storage_web.dart';
