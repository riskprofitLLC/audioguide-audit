/// Кодированная ошибка админки, которую показываем пользователю.
///
/// Текст ошибки резолвится по коду через ARB на языке админки
/// (см. adminErrorText), поэтому под EN-локалью сообщение не остаётся
/// русским. Технические исключения (GitHubException и пр.) — не для
/// показа пользователю, их текст остаётся в логе.
library;

/// Причины ошибок, видимые пользователю в админке.
enum AdminErrorCode {
  textNotInBundle,
  textCorrupted,
  /// В БД нет статьи точки: фолбэков на git/бандл нет — это ошибка.
  articleNotInDb,
  manifestUnavailable,
  tokenMissing,
  branchNotFound,
  fileUnavailable,
  poiNotFound,
  numberTaken,
  invalidLocationId,
  proxyAuth,
  saveConflict,
  proxyStatus,
  stressDbUnavailable,
  stressDbStatus,
  contentDbUnavailable,
  contentDbStatus,
  /// Техническая ошибка (сеть, GitHub API, таймаут) — показываем
  /// локализованный общий текст, сырые английские строки исключений
  /// пользователю не отдаём (N9-U1).
  unexpected,
}

class AdminUserException implements Exception {
  const AdminUserException(this.code, {this.params = const {}});

  final AdminErrorCode code;

  /// Параметры для ARB-плейсхолдеров ({path}, {poiId}, …).
  final Map<String, String> params;

  @override
  String toString() => 'AdminUserException($code, $params)';
}
