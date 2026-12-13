/// Провайдеры админ-панели: конфиг GitHub, сервис, авторизация.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../content/services/db_content_service.dart'
    show DbLocationContent, dbLocationContentProvider;
import '../../settings/services/app_settings.dart';
import '../models/sentence_method.dart';
import '../services/content_db_service.dart';
import '../services/exclusions_db_service.dart';
import '../services/github_content_service.dart';
import '../services/proxy_admin_service.dart';
import '../services/stress_db_service.dart';

/// Пароль админки НЕ хранится в бандле: вводится на экране входа,
/// живёт только в памяти ([adminPasswordProvider]) и обменивается
/// на сессионный токен прокси. Проверка — на сервере (POST /session);
/// клиентской проверки пароля нет.
/// Админка включена ТОЛЬКО в debug-сборках или с явным флагом
/// `--dart-define=ADMIN_ENABLED=true` (пункт 1 замечаний Sonnet,
/// компромисс до серверного прокси): в release-бандле для
/// посетителей роуты /admin* не регистрируются.
const kAdminEnabled = bool.fromEnvironment(
  'ADMIN_ENABLED',
  defaultValue: bool.fromEnvironment('dart.vm.product') == false,
);

/// Токен GitHub с правом записи в контент — задаётся при сборке:
/// `--dart-define=ADMIN_GITHUB_TOKEN=ghp_...`.
///
/// В prod-release токен ВШИТ в бандл по решению владельца 28.10
/// (админка работает с прода); в дефолтных/CI-сборках токена нет —
/// это контролирует tool/check_bundle_secrets.sh. Долгосрочно токен
/// уедёт на серверный прокси (tool/admin_proxy/README.md).
const kAdminGithubToken = String.fromEnvironment('ADMIN_GITHUB_TOKEN');

/// Репозиторий с контентом (`owner/name`).
const kAdminGithubRepo = String.fromEnvironment(
  'ADMIN_GITHUB_REPO',
  defaultValue: 'riskprofitLLC/audioguide',
);

/// Прод (свой сервер): правки идут через серверный прокси, GitHub
/// не участвует. Пустой URL — прежнее поведение (GitHub API).
const kAdminProxyUrl = String.fromEnvironment('ADMIN_PROXY_URL');

/// Абсолютный базовый URL прокси: относительный (`/audioguide/admin/api`)
/// резолвится same-origin от страницы — иначе локальная сборка не смогла
/// бы ходить в прокси без CORS.
String get kAdminProxyBaseUrl {
  final raw = kAdminProxyUrl;
  if (raw.isEmpty || raw.startsWith('http')) return raw;
  if (kIsWeb) return Uri.base.resolve(raw).toString();
  return raw;
}

/// Пароль прокси админки (обменивается на сессионный токен).
const kAdminProxyPassword = String.fromEnvironment('ADMIN_PROXY_PASSWORD');

final githubContentServiceProvider = Provider<GitHubContentService>((ref) {
  final GitHubContentService service;
  if (kAdminProxyBaseUrl.isNotEmpty) {
    service = ProxyAdminService(
      proxyUrl: kAdminProxyBaseUrl,
      password: ref.watch(adminPasswordProvider) ??
          (kAdminProxyPassword.isEmpty ? null : kAdminProxyPassword),
      client: http.Client(),
    );
  } else {
    service = GitHubContentService(
      token: kAdminGithubToken,
      repo: kAdminGithubRepo,
      client: http.Client(),
    );
  }
  ref.onDispose(service.close);
  return service;
});

/// БД ударений на сервере Frankfurt (ЭТАП 5 брифа tmp/brief-stress-db.md):
/// единый источник выделений обоих цветов, ходит через тот же прокси,
/// что и правки контента. Без `ADMIN_PROXY_URL` (локальный GitHub-режим)
/// сервис недоступен — редактор работает по инлайн-маркерам, как раньше.
final stressDbServiceProvider = Provider<StressDbService>((ref) {
  final StressDbService service;
  if (kAdminProxyBaseUrl.isNotEmpty) {
    service = ProxyStressDbService(
      proxyUrl: kAdminProxyBaseUrl,
      password: ref.watch(adminPasswordProvider) ??
          (kAdminProxyPassword.isEmpty ? null : kAdminProxyPassword),
      client: http.Client(),
    );
  } else {
    service = const UnavailableStressDbService();
  }
  ref.onDispose(service.close);
  return service;
});

/// Исключения предложений из языка (tr-TR) — таблица sentence_exclusions
/// на Frankfurt, ходит через тот же прокси. Без `ADMIN_PROXY_URL`
/// сервис недоступен — кнопка «Исключить из TR» покажет ошибку.
final exclusionsDbServiceProvider = Provider<ExclusionsDbService>((ref) {
  final ExclusionsDbService service;
  if (kAdminProxyBaseUrl.isNotEmpty) {
    service = ProxyExclusionsDbService(
      proxyUrl: kAdminProxyBaseUrl,
      password: ref.watch(adminPasswordProvider) ??
          (kAdminProxyPassword.isEmpty ? null : kAdminProxyPassword),
      client: http.Client(),
    );
  } else {
    service = const UnavailableExclusionsDbService();
  }
  ref.onDispose(service.close);
  return service;
});

/// Контент БД (статьи и предложения точек) — источник текстов админки.
/// Без `ADMIN_PROXY_URL` сервис недоступен: редактор падает на прежние
/// источники (ветка GitHub / бандл приложения).
final contentDbServiceProvider = Provider<ContentDbService>((ref) {
  final ContentDbService service;
  if (kAdminProxyBaseUrl.isNotEmpty) {
    service = ProxyContentDbService(
      proxyUrl: kAdminProxyBaseUrl,
      password: ref.watch(adminPasswordProvider) ??
          (kAdminProxyPassword.isEmpty ? null : kAdminProxyPassword),
      client: http.Client(),
    );
  } else {
    service = const UnavailableContentDbService();
  }
  ref.onDispose(service.close);
  return service;
});

/// Названия точек и локации из БД ВЫБРАННОГО языка — для оглавления
/// админки. Тот же источник, что у читателя ([dbLocationContentProvider]),
/// поэтому язык переключается вместе с общей локалью; null/ошибка —
/// оглавление берёт названия индекса бандла.
final adminOutlineTitlesProvider =
    FutureProvider.family<DbLocationContent?, String>((ref, islandId) async {
  return ref.watch(dbLocationContentProvider(islandId).future);
});

/// Пароль текущей админ-сессии — только в памяти, нигде не
/// персистится. Пусто — вход не выполнен.
final adminPasswordProvider = StateProvider<String?>((ref) => null);

/// Результат проверки пароля при входе.
enum AdminLoginResult { ok, wrongPassword, unavailable }

/// Проверка пароля при входе. Если задан прокси — единственный
/// источник правды сервер (POST /session); иначе (локальная сборка
/// без прокси) принимается любой непустой пароль.
final adminLoginVerifierProvider =
    Provider<Future<AdminLoginResult> Function(String password)>((ref) {
  final base = kAdminProxyBaseUrl;
  if (base.isEmpty) {
    return (password) async =>
        password.isNotEmpty ? AdminLoginResult.ok : AdminLoginResult.wrongPassword;
  }
  return (password) async {
    try {
      final res = await http
          .post(
            Uri.parse('$base/session'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'password': password}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) return AdminLoginResult.ok;
      if (res.statusCode == 401 || res.statusCode == 403) {
        return AdminLoginResult.wrongPassword;
      }
      return AdminLoginResult.unavailable;
    } catch (_) {
      return AdminLoginResult.unavailable;
    }
  };
});

/// Вход в админку: только в памяти — после перезапуска нужен новый вход.
final adminAuthedProvider =
    NotifierProvider<AdminAuthedNotifier, bool>(AdminAuthedNotifier.new);

class AdminAuthedNotifier extends Notifier<bool> {

  @override
  bool build() => false;

  void signIn() {
    state = true;
  }

  /// Выход из админки: снимает флаг входа и пароль из памяти.
  void signOut() {
    ref.read(adminPasswordProvider.notifier).state = null;
    state = false;
  }
}

/// Последняя открытая в админке точка («локация/poi-XX»):
/// /admin без явных параметров открывает её, а не первую
/// из индекса (память «с чего продолжить»).
final adminLastPoiProvider =
    NotifierProvider<AdminLastPoiNotifier, String?>(AdminLastPoiNotifier.new);

/// Все методы озвучки предложений из БД (таблица `sentence_methods`,
/// эндпоинт GET /stress/sentences прокси) — просмотр на /admin/methods.
/// Без прокси (локальная сборка) — пустой список.
final sentenceMethodsProvider =
    FutureProvider<List<SentenceMethod>>((ref) async {
  final service = ref.watch(githubContentServiceProvider);
  if (service is ProxyAdminService) {
    return service.fetchSentenceMethods();
  }
  return const [];
});

class AdminLastPoiNotifier extends Notifier<String?> {

  static const _key = 'admin_last_poi';

  @override
  String? build() => AppSettings().read(_key);

  /// Запоминает точку после УСПЕШНОЙ загрузки редактора.
  void remember(String islandId, String poiId) {

    final value = '$islandId/$poiId';

    AppSettings().write(_key, value);

    if (state != value) {
      state = value;
    }
  }
}

/// Очередь правок имён (манифесты регионов/локаций), ожидающих
/// единой кнопки «Сохранить»: путь файла → готовый JSON.
final pendingRenamesProvider =
    NotifierProvider<PendingRenamesNotifier, Map<String, String>>(
        PendingRenamesNotifier.new);

class PendingRenamesNotifier extends Notifier<Map<String, String>> {

  @override
  Map<String, String> build() => {};

  /// Ставит правку манифеста в очередь (последняя по пути — победа).
  void put(String path, String content) {

    state = {...state, path: content};
  }

  /// Убирает правку из очереди (пункт A3 замечаний Sonnet:
  /// очередь видима пользователю, каждую правку можно отменить).
  void remove(String path) {

    if (!state.containsKey(path)) {
      return;
    }

    final next = Map<String, String>.of(state);

    next.remove(path);

    state = next;
  }

  void clear() {

    state = {};
  }
}
