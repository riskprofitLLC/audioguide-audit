import '../../../core/constants/app_constants.dart';

/// Ссылка на страницу точки прода (36-й проход).
///
/// Один URL для «Поделиться» и генератора QR: раньше каждый
/// собирал строку сам, и печатные коды (`tool/gen_qr.py`) могли
/// разъехаться с тем, что делит приложение.
String poiWebUrl(String poiId, String islandId) {
  return '${AppConstants.webAppUrl}/#/poi/$poiId?island=$islandId';
}