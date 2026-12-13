import 'package:flutter/widgets.dart';

/// Только вертикальный скролл самого списка (depth == 0):
/// горизонтальный PageView галереи всплывает в тот же слушатель
/// и своим pixels ломал бы параллакс и шапку (A1).
bool isVerticalRootScroll(ScrollNotification notification) {
  return notification.metrics.axis == Axis.vertical &&
      notification.depth == 0;
}
