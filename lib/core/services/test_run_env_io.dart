// native: отличаем прогон тестов от приложения.
//
// `flutter test` выставляет переменную окружения FLUTTER_TEST=true
// (packages/flutter_tools, tester): под тестом боевые адреса
// недопустимы — прогон ходил на прод и зависел от его ответа.
import 'dart:io' show Platform;

bool get runningUnderFlutterTest =>
    Platform.environment['FLUTTER_TEST'] == 'true';