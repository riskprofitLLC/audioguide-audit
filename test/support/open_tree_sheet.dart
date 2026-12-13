import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/home/presentation/home_page.dart';
import 'package:island_guide/features/navigation/presentation/tree_navigation_sheet.dart';

/// Открывает шторку «Навигация по проекту» из контекста шелла
/// (главная): кнопки на главной и карте нет — тесты зовут функцию
/// напрямую, получая тот же маршрут «шторка внутри шелл-навигатора».
/// Future не ждём: он завершается только закрытием шторки.
Future<void> openTreeSheetFromShell(
  WidgetTester tester, {
  bool focusSearch = false,
}) async {
  final context = tester.element(find.byType(HomePage));
  unawaited(showTreeNavigationSheet(context, focusSearch: focusSearch));
  await tester.pumpAndSettle();
}