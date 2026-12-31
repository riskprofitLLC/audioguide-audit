import 'package:flutter/material.dart';

import '../../app/navigation/navigation_shell.dart';
import '../../app/overlay_tracker.dart';

/// Показывает SnackBar НАД парящей капсулой навигации.
///
/// Обычный floating SnackBar встаёт у нижней кромки экрана, а
/// капсула навигации парит поверх неё — кнопка действия
/// («Отменить») оказывается перекрытой и недоступной (P0-2,
/// 6-й проход). Хелпер задаёт нижний отступ
/// [NavigationShell.sheetBottomInset] (на десктопе капсулы нет —
/// обычные 24) и поднимает плашку над видимым мини-плеером.
/// Стиль берётся из snackBarTheme приложения.
///
/// Действия: [actionLabel] — одиночное (слот SnackBar.action),
/// два действия едут рядом под текстом; любая комбинация из
/// action/secondary допустима (N-F16).
void showAppSnackBar(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  String? secondaryActionLabel,
  VoidCallback? secondaryOnAction,
  Duration duration = const Duration(seconds: 4),
}) {
  // Пока мини-плеер виден, он занимает ту же зону над капсулой.
  final lift = miniPlayerVisible.value && modalSheetOpenCount.value == 0
      ? 66.0
      : 0.0;

  // N-F16: любая комбинация действий безопасна — раньше второе действие
  // без первого роняло null-check на `actionLabel!`.
  final actions = <SnackBarAction>[
    if (actionLabel != null)
      SnackBarAction(
        label: actionLabel,
        onPressed: () {
          onAction?.call();
        },
      ),
    if (secondaryActionLabel != null)
      SnackBarAction(
        label: secondaryActionLabel,
        onPressed: () {
          secondaryOnAction?.call();
        },
      ),
  ];

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      // N-F8: при двух действиях обе кнопки едут вторым рядом под текстом
      // (слот SnackBar.action типизирован одним SnackBarAction, а в один
      // ряд с длинным сообщением обе кнопки на телефоне не влезают).
      content: actions.length < 2
          ? Text(message)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(message),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: actions,
                ),
              ],
            ),
      behavior: SnackBarBehavior.floating,
      duration: duration,
      // Flutter по умолчанию делает SnackBar с кнопкой «вечным»
      // (persist = action != null): плашка с «Отменить» не уходила
      // по таймеру и висела на экране. Таймер должен работать.
      persist: false,
      margin: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        NavigationShell.sheetBottomInset(context) + lift,
      ),
      action: actions.length == 1 ? actions.first : null,
    ),
  );
}
