/// Фиксированная русская локаль ИНТЕРФЕСА админки (TASK ADMIN-UI-RU-ONLY).
///
/// Решение владельца 02.12.2026: интерфейс панели админа ВСЕГДА русский,
/// а переключатель «RU | EN» меняет только язык КОНТЕНТА (заголовки
/// локаций, статьи, предложения, аудио, выделения). Поэтому все строки
/// UI под `/admin*` резолвятся этой локалью, а не общей [localeProvider].
///
/// Обёртка нужна и на поверхностях вне маршрута админки: диалоги и
/// шторки поднимаются на корневой навигатор (`showDialog` /
/// `showModalBottomSheet` с `useRootNavigator` по умолчанию), то есть
/// ВЫШЕ маршрутной обёртки и без неё снова уходили бы в общую локаль.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../../l10n/app_localizations.dart';

/// Локаль интерфейса админки — единственная и неизменная.
const Locale kAdminUiLocale = Locale('ru');

/// Строки интерфейса админки БЕЗ обращения к дереву.
///
/// Нужен там, где строки вычисляются в аргументах виджета: диалоги и
/// шторки поднимаются на корневой навигатор, а `AdminRuLocale(child:
/// AlertDialog(title: Text(adminUiL10n()...)))` вычисляет `appL10n` ДО
/// построения обёртки — по контекту снаружи, то есть на локали читателя.
/// Явный резолвер делает интерфейс админки русским независимо от того,
/// где стоит вызов.
AppLocalizations adminUiL10n() => lookupAppLocalizations(kAdminUiLocale);

/// Подставляет русскую локаль всему поддереву админки.
///
/// Делегаты те же, что у приложения (`lib/app/app.dart`): своя ветка
/// [Localizations] лишь перекрывает локаль для потомков, читательское
/// приложение выше по дереву не затрагивает.
class AdminRuLocale extends StatelessWidget {
  const AdminRuLocale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Localizations(
      locale: kAdminUiLocale,
      delegates: const [
        AppLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      child: child,
    );
  }
}