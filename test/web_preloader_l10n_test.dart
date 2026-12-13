// N15 аудита #3: подпись брендированного прелоадера (web/index.html)
// локализуется по языку браузера — в EN-браузере показывается английский
// текст, а не «Офлайн-гид по побережью». ARB в статический index.html
// не достаёт, поэтому локализация — JS по navigator.language.
// N9-U3: deep-link ?lang=ru|en (в query адреса или внутри hash #/...?lang=)
// задаёт язык документа (<html lang>) и прелоадера раньше navigator.language.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final html = File('web/index.html').readAsStringSync();
  // Скрипты вынесены из index.html во внешние файлы (CSP без
  // 'unsafe-inline'): lang-init.js — в <head>, preloader.js — в конце body.
  final langInit = File('web/lang-init.js').readAsStringSync();
  final preloader = File('web/preloader.js').readAsStringSync();

  test('прелоадер имеет id для JS-локализации', () {
    expect(html, contains('id="preloader-sub"'));
  });

  test('скрипт прелоадера выбирает текст по navigator.language', () {
    expect(preloader, contains('navigator.language'));
    // обе локали присутствуют: ru-дефолт в разметке, en — в скрипте
    expect(html, contains('Офлайн-гид по побережью'));
    expect(preloader, contains('Offline guide to the coast'));
  });

  test('дефолтный текст прелоадера — ru (фолбэк без JS), en подставляет скрипт',
      () {
    final subDiv = RegExp(
      r'<div class="preloader-sub" id="preloader-sub">([^<]*)</div>',
    ).firstMatch(html);
    expect(subDiv, isNotNull);
    expect(subDiv!.group(1), 'Офлайн-гид по побережью');
  });

  test('N9-U3: ?lang= из URL задаёт <html lang> и язык прелоадера', () {
    // скрипт в <head> читает lang из query адреса и из hash-фрагмента (#/...?lang=)
    expect(langInit, contains('window.location.search'));
    expect(langInit, contains('window.location.hash'));
    expect(langInit, contains('document.documentElement.lang = lang'));
    // прелоадер берёт window.__islandGuideLang раньше navigator.language
    expect(preloader, contains('window.__islandGuideLang ||'));
    // поддерживаемые коды — ru/en/tr/de, дефолт ru (как <html lang="ru">)
    expect(langInit, contains("var supported = { ru: true, en: true, tr: true, de: true }"));
    expect(html, contains('<html lang="ru">'));
    // inline-скриптов в index.html не осталось (CSP без unsafe-inline)
    expect(html, isNot(contains('<script>')));
  });
}
