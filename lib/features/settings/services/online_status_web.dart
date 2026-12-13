import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Web: честный сигнал браузера (navigator.onLine) — false, когда
/// соединение пропало; запрос pack'а офлайн сразу помечается offline.
bool isOnlineNow() => web.window.navigator.onLine;

/// Web: настоящий слушатель браузерного события `online` (N6-F2) —
/// при возврате сети сработает колбэк (повтор упавшей скачки пака).
/// Возвращает функцию отписки.
void Function() addOnlineListener(void Function() onOnline) {
  final jsHandler = ((web.Event _) => onOnline()).toJS;
  web.window.addEventListener('online', jsHandler);
  return () => web.window.removeEventListener('online', jsHandler);
}
