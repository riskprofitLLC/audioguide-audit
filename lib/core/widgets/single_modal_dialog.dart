import 'package:flutter/material.dart';

import '../../app/overlay_tracker.dart';

/// Показывает диалог ЕДИНСТВЕННОЙ модальной поверхностью (TASK V/R2c).
///
/// Открытие диалога закрывает всё открытое, что НЕ цепочка его
/// предков: диалог, поднятый ИЗ шторки, свою шторку не трогает,
/// а вот чужая открытая поверхность гасится — две независимые
/// поверхности одновременно не живут (жалоба владельца).
///
/// Закрытие чужих поверхностей ЖДЁТСЯ перед показом: push в
/// навигатор с незавершённой анимацией pop отменяет pop, и две
/// поверхности сосуществуют (эталон — [showAppBottomSheet]).
///
/// Диалог инкрементирует [modalSheetOpenCount] на время показа:
/// пилюля мини-плеера живёт НАД Navigator'ом и раньше висела прямо
/// поверх AlertDialog. Снятие — на ВСЕХ путях (`whenComplete` и
/// `catch`), поэтому синхронный throw (контекст без Navigator) не
/// оставляет счётчик поднятым.
///
/// Содержимое оборачивается в [ActiveModalScope] с выданным
/// идентификатором, поэтому вложенные диалоги находят родителя.
Future<T?> showSingleModalDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  // Пилюля мини-плеера прячется на время диалога.
  modalSheetOpenCount.value++;

  final parentId = ActiveModalScope.maybeIdOf(context);

  final pendingClose = closeUnrelatedModalSurfaces(parentId);

  Future<T?> openDialog() {
    int? surface;

    try {
      surface = beginSingleModalSurface(context);
      return showDialog<T>(
        context: context,
        barrierDismissible: barrierDismissible,
        builder: (dialogContext) => ActiveModalScope(
          surfaceId: surface!,
          child: builder(dialogContext),
        ),
      ).whenComplete(() {
        modalSheetOpenCount.value--;

        endSingleModalSurface(surface!);
      });
    } catch (_) {
      modalSheetOpenCount.value--;

      final opened = surface;

      if (opened != null) {
        endSingleModalSurface(opened);
      }

      rethrow;
    }
  }

  if (pendingClose == null) {
    return openDialog();
  }

  return pendingClose.then((_) {
    // coverage:ignore-start
    // в микрозадачах, до первого кадра, поэтому снять контекст с дерева
    // «между» вызовом и колбэком из теста нельзя
    if (!context.mounted) {
      modalSheetOpenCount.value--;

      return Future<T?>.value();
    }
    // coverage:ignore-end

    return openDialog();
  });
}