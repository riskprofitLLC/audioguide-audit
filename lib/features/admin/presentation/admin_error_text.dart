/// Резолв ошибки админки в локализованный текст для показа пользователю.
///
/// AdminUserException мапится по коду на ARB-ключ языка админки.
/// Известные технические исключения (GitHubException, таймаут, обрыв сети)
/// мапятся на общий локализованный код unexpected — сырые английские
/// строки вида 'GET … → 500' пользователю не показываем (N9-U1).
/// Совсем неизвестные ошибки пока проходят как есть — это лог.
library;

import 'dart:async';

import 'package:http/http.dart' as http;

import '../../../l10n/app_localizations.dart';
import '../services/admin_user_exception.dart';
import '../services/github_content_service.dart';

String adminErrorText(AppLocalizations l10n, Object error) {
  if (error is GitHubException ||
      error is TimeoutException ||
      error is http.ClientException) {
    return l10n.adminErrUnexpected;
  }
  if (error is AdminUserException) {
    final p = error.params;
    switch (error.code) {
      case AdminErrorCode.textNotInBundle:
        return l10n.adminErrTextNotInBundle;
      case AdminErrorCode.textCorrupted:
        return l10n.adminErrTextCorrupted;
      case AdminErrorCode.articleNotInDb:
        return l10n.adminErrArticleNotInDb;
      case AdminErrorCode.manifestUnavailable:
        return l10n.adminErrManifestUnavailable;
      case AdminErrorCode.tokenMissing:
        return l10n.adminErrTokenMissing;
      case AdminErrorCode.branchNotFound:
        return l10n.adminErrBranchNotFound(p['branch'] ?? '');
      case AdminErrorCode.fileUnavailable:
        return l10n.adminErrFileUnavailable(p['path'] ?? '');
      case AdminErrorCode.poiNotFound:
        return l10n.adminErrPoiNotFound(p['poiId'] ?? '');
      case AdminErrorCode.numberTaken:
        return l10n.adminErrNumberTaken(p['number'] ?? '', p['id'] ?? '');
      case AdminErrorCode.invalidLocationId:
        return l10n.adminErrInvalidLocationId;
      case AdminErrorCode.proxyAuth:
        return l10n.adminErrProxyAuth;
      case AdminErrorCode.saveConflict:
        return l10n.adminErrSaveConflict(p['detail'] ?? '');
      case AdminErrorCode.proxyStatus:
        return l10n.adminErrProxyStatus(p['status'] ?? '');
      case AdminErrorCode.stressDbUnavailable:
        return l10n.adminErrStressDbUnavailable;
      case AdminErrorCode.contentDbUnavailable:
        return l10n.adminErrContentDbUnavailable;
      case AdminErrorCode.contentDbStatus:
      case AdminErrorCode.stressDbStatus:
        return l10n.adminErrStressDbStatus(p['status'] ?? '');
      case AdminErrorCode.unexpected:
        return l10n.adminErrUnexpected;
    }
  }
  return '$error';
}
