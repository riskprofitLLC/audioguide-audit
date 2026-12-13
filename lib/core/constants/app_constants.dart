class AppConstants {
  AppConstants._(); // coverage:ignore-line


  static const String dbDirectory = 'db';


  static const String dbFileName = 'island_guide.db';

  // Версия приложения — стандарт РОВНО ИЗ ДВУХ ЦИФР (решение
  // владельца): «1.0», не semver и не три числа. Менять только с
  // его согласия. Показывается в настройках («О приложении»).
  static const String appVersion = '1.0';


  // База для share-ссылок (deep-link на веб-версию). Прямой
  // адрес продакшена на Layero — без промежуточных редиректов
  // (прежде указывал на 308-редирект Vercel, и судьба ссылки
  // зависела от постороннего сервиса) (P1-5, 7-й проход).
  static const String webAppUrl = 'https://ednar.duckdns.org/audioguide';


  /// Базовый путь приложения на сервере (N22): префикс, под которым
  /// отдаётся сборка и живёт audio-store (`/audioguide/`). Переопределяется
  /// при сборке для деплоя под другим путём:
  /// `--dart-define=AUDIO_BASE_PATH=/custom/`.
  static const String audioBasePath = String.fromEnvironment(
    'AUDIO_BASE_PATH',
    defaultValue: '/audioguide/',
  );
}
