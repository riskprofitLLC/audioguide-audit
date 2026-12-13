import 'package:flutter/widgets.dart';

import '../../../l10n/l10n.dart';
import '../models/poi.dart';

/// Заголовок точки для любого UI.
///
/// Название приходит только из БД (`content_meta.title` выбранного языка,
/// см. [Poi.title]); бундлового и пакового дубля заголовков нет. Если записи
/// в БД на этом языке нет — честное «название недоступно», а не чужое или
/// пустое название.
String poiTitleForUi(BuildContext context, Poi poi) {
  final title = poi.title;
  if (title != null && title.isNotEmpty) return title;
  return appL10n(context).poiTitleMissing;
}

/// Подпись точки с номером маршрута («3. Название») — общая для дерева
/// навигации и списков; без названия в БД номер остаётся, название честное.
String poiNumberedTitleForUi(BuildContext context, Poi poi) {
  final number = poi.number;
  if (number == null) return poiTitleForUi(context, poi);
  return '$number. ${poiTitleForUi(context, poi)}';
}