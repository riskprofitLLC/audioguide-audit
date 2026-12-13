/// Съёмная инструментация карты (AU-X5).
///
/// Зачем: «Bad state: No element» приходит в консоль БЕЗ стека — поймавший
/// код логирует только сообщение. Чтобы владелец мог снять стек на своём
/// устройстве одной строкой адреса, точки разрешения тапа и сборки оверлеев
/// при включённом флаге пишут полный стек.
///
/// Включение ЯВНОЕ и на поведение не влияет:
///  * флаг сборки `--dart-define=PI_MAP_TRACE=1`;
///  * web — параметр адреса `trace=1`, в т.ч. внутри хеша (`#/map?trace=1`),
///    чтобы включать на проде без пересборки и без деплоя.
library;

import 'package:flutter/foundation.dart';

import '../../../core/utils/logger.dart';

const bool _kCompileTimeTrace = bool.fromEnvironment('PI_MAP_TRACE');

bool? _cached;

/// Включена ли подробная трассировка карты.
bool get mapTraceEnabled {
  final cached = _cached;
  if (cached != null) return cached;
  final enabled = _resolve();
  _cached = enabled;
  return enabled;
}

bool _resolve() {
  return resolveMapTrace(
    compileTime: _kCompileTimeTrace,
    isWeb: kIsWeb,
    base: kIsWeb ? Uri.base : null,
  );
}

/// Чистое решение «включена ли трассировка» — вынесено для тестов.
///
/// [compileTime] — флаг сборки `--dart-define=PI_MAP_TRACE=1`;
/// [isWeb] — только web читает адрес; [base] — адрес страницы
/// (битый адрес не включает трассировку).
@visibleForTesting
bool resolveMapTrace({
  required bool compileTime,
  required bool isWeb,
  required Uri? base,
}) {
  if (compileTime) return true;
  if (!isWeb) return false;
  try {
    return base != null && mapTraceFlagFromUri(base);
  } catch (_) {
    // Битый адрес не должен ронять включение инструментации.
    return false;
  }
}


/// Признак `trace=1` в адресе: и в query, и во фрагменте хеш-роутинга.
///
/// Чистая функция — покрывается тестом без браузера.
@visibleForTesting
bool mapTraceFlagFromUri(Uri uri) {
  if (uri.queryParameters['trace'] == '1') return true;
  // Хеш-роутинг go_router: параметры живут во фрагменте (`#/map?trace=1`).
  final question = uri.fragment.indexOf('?');
  if (question < 0) return false;
  final params = Uri.splitQueryString(uri.fragment.substring(question + 1));
  return params['trace'] == '1';
}

/// Сброс кеша решения — для тестов (флаг читается заново).
void debugResetMapTraceForTests() {
  _cached = null;
}


/// Лог ошибки карты ПОЛНЫМ стеком — только при включённой трассировке.
///
/// Вызывающий код обязан брать `stack` из `catch (error, stack)`: без него
/// «Bad state: No element» в консоли остаётся сообщением без адреса (AU-X5).
void mapTraceError(String point, Object error, StackTrace stack) {
  if (!mapTraceEnabled) return;
  AppLogger.error('[MapTrace] $point', error: error, stackTrace: stack);
}


/// Метка точки входа (разрешение тапа, сборка оверлеев) — тоже только
/// при включённой трассировке: связывает стек с конкретным шагом.
void mapTraceStep(String step) {
  if (!mapTraceEnabled) return;
  AppLogger.info('[MapTrace] $step');
}