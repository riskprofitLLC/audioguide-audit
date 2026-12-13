/// Native: отдельного connectivity-плагина нет, поэтому считаем сеть
/// доступной — офлайн ловится по ошибке скачки (SocketException и т.п.)
/// и классифицируется в [isOfflineError] сервиса паков.
bool isOnlineNow() => true;

/// Native: браузерного события `online` нет — no-op, отписка пустая.
void Function() addOnlineListener(void Function() onOnline) => () {};
