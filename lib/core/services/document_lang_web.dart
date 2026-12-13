import 'package:web/web.dart' as web;

/// Держит `<html lang>` в синхроне с локалью приложения
/// (скринридеры и переводчики ориентируются на него).
void setDocumentLang(String lang) {
  final root = web.document.documentElement;
  if (root != null) {
    root.setAttribute('lang', lang);
  }
}
