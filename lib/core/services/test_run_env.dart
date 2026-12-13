/// Признак прогона под `flutter test`.
///
/// V1 audit-code2: тесты уходили в продовую БД и боевой audio-store
/// (161 запрос из 47 файлов), поэтому сетевые дефолты приложения под
/// тестом обязаны быть локальными — иначе результат прогона зависит от
/// сети и от состояния прода.
library;

export 'test_run_env_io.dart'
    if (dart.library.js_interop) 'test_run_env_stub.dart';