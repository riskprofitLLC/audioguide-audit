export 'online_status_io.dart'
    if (dart.library.js_interop) 'online_status_web.dart';

/// Функция отписки слушателя.
typedef OnlineListenerDispose = void Function();

/// Регистрация слушателя «сеть вернулась» (N6-F2): web — браузерное
/// событие `online`, native — no-op (там возврат приложения в foreground
/// ловит AppLifecycleState.resumed в app.dart). Возвращает отписку.
typedef OnlineListenerRegistrar = OnlineListenerDispose Function(
  void Function() onOnline,
);
