/// Единый источник языка контента админки.
///
/// Переключатель «RU | EN» в шапке редактора меняет ОБЩУЮ локаль
/// приложения (`localeProvider`) — язык один на всё: интерфейс, статья,
/// аудиофайлы предложений, выделенные слова, оглавление и CRUD.
/// Отдельной локали админки нет, поэтому любой компонент берёт язык
/// отсюда, а не своей константой.
library;

import 'package:flutter/widgets.dart' show Locale;

import '../../content/services/lang_pack_service.dart' show packLocaleForUiLocale;

/// Язык контента, когда локаль не резолвится в пак (неизвестный код).
const String kAdminFallbackLang = 'ru-RU';

/// Язык контента (`ru-RU`/`en-US`) от общей локали приложения.
String adminLangForUiLocale(Locale locale) =>
    packLocaleForUiLocale(locale) ?? kAdminFallbackLang;

/// Язык манифестов предложений в репозитории контента.
///
/// Посегментные манифесты других языков в git не лежат: сверка «текст ↔
/// аудио» делается только для этого языка, иначе русские слова манифеста
/// дали бы ложное «расхождение» на английском тексте.
const String kAdminRepoManifestLang = 'ru-RU';