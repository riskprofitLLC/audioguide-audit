import 'package:flutter/widgets.dart';

import '../../../l10n/l10n.dart';

/// Название объекта каталога (регион / локация / маршрут) для любого UI.
///
/// Имена каталога живут только в БД (`content_meta`, field=`name`) и
/// приезжают на язык контента поисковыми индексами — в бандле русского
/// дубля нет. Нет имени на выбранном языке — честное «название
/// недоступно», а не русский дубль и не пустая строка.
String catalogNameForUi(BuildContext context, String? name) {
  if (name != null && name.trim().isNotEmpty) return name;
  return appL10n(context).catalogNameMissing;
}