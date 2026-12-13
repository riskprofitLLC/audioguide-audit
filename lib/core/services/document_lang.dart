/// Выставляет `<html lang>` на web; на native — no-op.
library;

export 'document_lang_io.dart'
    if (dart.library.js_interop) 'document_lang_web.dart';
