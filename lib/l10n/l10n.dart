import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

/// Доступ к локализации интерфейса.
///
/// В приложении delegates подключены в `MaterialApp.router`
/// (lib/app/app.dart), и локаль берётся из дерева. В widget-тестах,
/// которые поднимают голый `MaterialApp` без delegates, фолбэк на ru —
/// тесты видят прежний русский текст.
AppLocalizations appL10n(BuildContext context) {
  final fromTree = Localizations.of<AppLocalizations>(
    context,
    AppLocalizations,
  );

  return fromTree ?? lookupAppLocalizations(const Locale('ru'));
}
