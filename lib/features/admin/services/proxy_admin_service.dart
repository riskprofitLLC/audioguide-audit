/// Правки контента через серверный прокси на собственном сервере.
///
/// GitHub-репозиторий удалён (12.11.2026): правки живут в локальном
/// git на Frankfurt, клиент ходит только в прокси — токен и пароль
/// из бандла уходят. Контракт — `tool/admin_proxy/README.md`.
///
/// Наследник [GitHubContentService]: потребители (AdminContentOps,
/// редактор, CRUD) работают без изменений.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'admin_http.dart';
import 'github_content_service.dart';
import '../models/sentence_method.dart';
import 'admin_user_exception.dart';

class ProxyAdminService extends GitHubContentService {

  /// [password] — пароль прокси (тот, что введён на экране входа).
  ProxyAdminService({
    required this.proxyUrl,
    String? password,
    http.Client? client,
  })  : _client = client ?? http.Client(),
        password = password ?? '',
        super(
          token: '',
          repo: '',
          branch: kAdminEditsBranch,
          baseBranch: kAdminBaseBranch,
        );

  /// Базовый URL прокси, например `https://ednar.duckdns.org/audioguide/admin/api`.
  final String proxyUrl;

  /// Пароль входа: прокси обменивает его на сессионный токен.
  final String password;

  final http.Client _client;

  static const _timeout = Duration(seconds: 30);

  /// Читает файл через прокси.
  ///
  /// [fromBranch] — явная ветка чтения (`main` — версия деплоя): прокси
  /// отдаёт контент ИМЕННО из неё и 404, если файла там нет. Без
  /// параметра поведение прежнее — сервер сам пробует content-edits
  /// и фолбэчит на main.
  @override
  Future<GhFileContent?> fetchFile(String path, {String? fromBranch}) {
    return _fetch(path, fromBranch);
  }

  @override
  Future<GhFileContent?> fetchFromBranch(String path, String ref) {
    return _fetch(path, ref);
  }

  Future<GhFileContent?> _fetch(String path, String? branch) async {
    final token = await _session();
    if (token == null) return null;

    final query = <String, String>{'path': path};

    if (branch != null) {
      query['branch'] = branch;
    }

    final uri = Uri.parse('$proxyUrl/file').replace(queryParameters: query);
    final res = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(_timeout);

    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) {
      throw AdminUserException(AdminErrorCode.proxyStatus, params: {'status': '${res.statusCode} ${res.body}'});
    }

    final data = tryDecodeJsonObject(res.body);

    if (data == null) {
      throw AdminUserException(AdminErrorCode.proxyStatus,
          params: {'status': '${res.statusCode} (не-JSON ответ)'});
    }

    // Фактическая ветка ответа важнее запрошенной: прокси мог
    // отдать main как фолбэк явного content-edits.
    final served = data['branch'] as String?;

    return GhFileContent(
      content: data['content'] as String? ?? '',
      sha: data['sha'] as String? ?? '',
      fromEditsBranch: data['fromEditsBranch'] as bool? ??
          (served == kAdminEditsBranch),
      branch: served ?? branch,
    );
  }

  @override
  Future<void> commitFiles(
    List<GhCommitFile> files,
    String message,
  ) async {
    await commitChanges(files: files, deletes: const [], message: message);
  }

  @override
  Future<void> commitChanges({
    required List<GhCommitFile> files,
    required List<String> deletes,
    required String message,
  }) async {
    if (files.isEmpty && deletes.isEmpty) return;

    final token = await _session();
    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final res = await _client.post(
      Uri.parse('$proxyUrl/commit'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json; charset=utf-8',
      },
      body: jsonEncode({
        'files': [
          for (final f in files) {'path': f.path, 'content': f.content},
        ],
        'message': message,
      }),
    ).timeout(_timeout);

    if (res.statusCode != 200) {
      // 409 — коммит не применился (ветка занята другой операцией или
      // дерево на сервере изменено извне): просим перечитать и применить
      // правки поверх новой версии, а не перезаписывать молча.
      if (res.statusCode == 409) {
        throw AdminUserException(AdminErrorCode.saveConflict, params: {'detail': _errorText(res.body)});
      }
      throw AdminUserException(AdminErrorCode.proxyStatus, params: {'status': '${res.statusCode} ${res.body}'});
    }
  }

  /// Текст ошибки из JSON-ответа прокси (или пусто, если тело не JSON).
  static String _errorText(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map && data['error'] is String) return data['error'] as String;
    } catch (_) { /* не JSON — вернём пусто */ }
    return '';
  }

  /// Все методы озвучки предложений из БД (таблица `sentence_methods`):
  /// island/poi/sentence/voice — для визуального просмотра на /admin/methods.
  Future<List<SentenceMethod>> fetchSentenceMethods() async {
    final token = await _session();
    if (token == null) {
      throw const AdminUserException(AdminErrorCode.proxyAuth);
    }

    final res = await _client.get(
      Uri.parse('$proxyUrl/stress/sentences'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(_timeout);

    if (res.statusCode != 200) {
      throw AdminUserException(AdminErrorCode.proxyStatus, params: {'status': '${res.statusCode} ${res.body}'});
    }
    final data = tryDecodeJsonList(res.body);

    if (data == null) {
      throw AdminUserException(AdminErrorCode.proxyStatus,
          params: {'status': '${res.statusCode} (не-JSON ответ)'});
    }

    return [
      for (final e in data)
        if (e is Map) SentenceMethod.fromJson(Map<String, dynamic>.from(e)),
    ];
  }

  /// Сеанс прокси: пароль обменивается на токен один раз;
  /// параллельные вызовы делят один запрос (ProxySession).
  late final ProxySession _sessionHelper = ProxySession(
    proxyUrl: proxyUrl,
    password: password,
    client: _client,
    timeout: _timeout,
  );

  Future<String?> _session() => _sessionHelper.token();

  /// Закрывает HTTP-клиент (и базовый, и собственный).
  @override
  void close() {
    _client.close();
    super.close();
  }
}
