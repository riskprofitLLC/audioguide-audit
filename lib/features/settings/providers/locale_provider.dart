import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/document_lang.dart';
import '../services/app_settings.dart';

/// Поддерживаемые локали интерфейса (l10n-фундамент):
/// ru — дефолт и шаблон ARB, en, tr и de — загружаемые pack'и.
const List<Locale> kSupportedLocales = <Locale>[
  Locale('ru'),
  Locale('en'),
  Locale('tr'),
  Locale('de'),
];

/// Локаль по умолчанию — русский.
const Locale kDefaultLocale = Locale('ru');

/// Локаль по коду языка ('ru'/'en'/'tr'/'de'), если поддержана; иначе null.
Locale? localeFromCode(String? code) {
  if (code == null || code.isEmpty) {
    return null;
  }

  for (final supported in kSupportedLocales) {
    if (supported.languageCode == code) {
      return supported;
    }
  }

  return null;
}

/// Чистая резолюция локали приложения: сохранённый выбор
/// ([savedCode]) > системная локаль, если поддержана > ru.
Locale resolveAppLocale({String? paramCode, String? savedCode, Locale? systemLocale}) {
  // N8-UI-6: явный ?lang= из адреса всегда побеждает сохранённый выбор
  // и системную локаль — deep link должен применяться детерминированно.
  final fromParam = localeFromCode(paramCode);

  if (fromParam != null) {
    return fromParam;
  }

  final saved = localeFromCode(savedCode);

  if (saved != null) {
    return saved;
  }

  final system = localeFromCode(systemLocale?.languageCode);

  if (system != null) {
    return system;
  }

  return kDefaultLocale;
}

/// `?lang=` из URL: валидный поддержанный код или null.
Locale? localeFromLangParam(String? raw) => localeFromCode(raw);

/// Сырой `lang` из URI: сначала query (`?lang=`), затем query внутри
/// hash-фрагмента (`#/home?lang=` — web-hash-навигация).
String? langParamFromUri(Uri uri) {
  final fromQuery = uri.queryParameters['lang'];
  if (fromQuery != null && fromQuery.isNotEmpty) {
    return fromQuery;
  }
  final fragment = uri.fragment;
  if (fragment.contains('?')) {
    final fromHash = Uri.splitQueryString(fragment.split('?').last)['lang'];
    if (fromHash != null && fromHash.isNotEmpty) {
      return fromHash;
    }
  }
  return null;
}

/// `?lang=` из стартового URL приложения (только web — там hash-навигация
/// и Uri.base отражает адрес браузера; на native стартовый deep link
/// приходит через роутер и hook'и навигации).
String? initialLangParam() {
  if (!kIsWeb) {
    return null;
  }
  return langParamFromUri(Uri.base);
}

/// Текущая локаль интерфейса. Персист — ключ `app_locale`
/// (native — таблица settings SQLite, web — localStorage).
final localeProvider = NotifierProvider<LocaleController, Locale>(
  LocaleController.new,
);

/// N17: счётчик повторных применений `?lang=` с уже активной локалью.
/// Такой deep link не меняет [localeProvider] (нет события), но бутстрап
/// языкового пака обязан перезапуститься — watcher слушает и этот счётчик.
final langParamNonceProvider = StateProvider<int>((ref) => 0);

class LocaleController extends Notifier<Locale> {
  static const _key = 'app_locale';

  @override
  Locale build() {
    final system = WidgetsBinding.instance.platformDispatcher.locale;

    // N8-UI-6: ?lang= из стартового адреса применяется синхронно, до
    // первого кадра. НЕ персистим здесь: пока пак не скачан, сохранённый
    // выбор не должен перекрывать системную локаль при следующем запуске —
    // персист делает setLocale, когда пак готов (см. languagePackWatcher).
    final param = localeFromLangParam(initialLangParam());

    if (param != null) {
      setDocumentLang(param.languageCode);
      return param;
    }

    final resolved = resolveAppLocale(
      savedCode: AppSettings().read(_key),
      systemLocale: system,
    );
    setDocumentLang(resolved.languageCode);
    return resolved;
  }

  /// Выбор пользователя: пишется в настройки и применяется сразу.
  /// Персист пишется ДО early return: deep link ?lang=en при уже
  /// резолвнутой en-локали (системная локаль) обязан всё равно
  /// сохранить выбор — иначе после reload язык теряется.
  void setLocale(Locale locale) {
    final resolved = localeFromCode(locale.languageCode);

    if (resolved == null) {
      return;
    }

    AppSettings().write(_key, resolved.languageCode);

    if (state == resolved) {
      return;
    }

    state = resolved;
    setDocumentLang(resolved.languageCode);
  }

  /// A8-2: временно удерживает локаль интерфейса БЕЗ персиста — на старте
  /// локаль != ru с неготовым pack'ом держим на bundled-языке (ru), пока
  /// pack качается: иначе окно смешанного языка (en-хром + ru-контент).
  /// Когда pack приземлится, watcher применит целевую локаль через
  /// [setLocale] (уже с персистом) — UI и контент переключатся вместе.
  void holdLocale(Locale locale) {
    final resolved = localeFromCode(locale.languageCode);

    if (resolved == null || state == resolved) {
      return;
    }

    state = resolved;
    setDocumentLang(resolved.languageCode);
  }

  /// Применяет `?lang=` из адреса (deep link): валидный код —
  /// переключает язык, мусор игнорируется. Это ЯВНОЕ действие
  /// пользователя — выбор персистится сразу (A8-1). Автоматический
  /// стартовый путь (build) так не делает: там ?lang= сохраняется
  /// только после успешной загрузки пака (см. languagePackWatcher).
  ///
  /// N17: если локаль уже активна, state не меняется и watcher'ы не
  /// срабатывают — тогда bump'аем [langParamNonceProvider], чтобы бутстрап
  /// пака (повтор скачки после падения) перезапустился.
  void applyLangParam(String? raw) {
    final fromParam = localeFromLangParam(raw);

    if (fromParam == null) {
      return;
    }

    final wasActive = state == fromParam;
    setLocale(fromParam);
    if (wasActive) {
      ref.read(langParamNonceProvider.notifier).state++;
    }
  }
}
