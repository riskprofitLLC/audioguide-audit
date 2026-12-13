// N8-UI-6: deep-link ?lang= детерминирован — явный параметр из адреса
// всегда побеждает сохранённую и системную локаль (приоритет в
// resolveAppLocale), а langParamFromUri читает и query, и hash-фрагмент.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/settings/providers/locale_provider.dart';

void main() {
  group('langParamFromUri', () {
    test('query: ?lang=en', () {
      expect(
        langParamFromUri(Uri.parse('https://x.app/home?lang=en')),
        'en',
      );
    });

    test('hash-навигация: #/map?lang=ru', () {
      expect(
        langParamFromUri(Uri.parse('https://x.app/#/map?lang=ru')),
        'ru',
      );
    });

    test('query важнее hash, мусор и пустое значение игнорируются', () {
      expect(
        langParamFromUri(Uri.parse('https://x.app/?lang=ru#/home?lang=en')),
        'ru',
      );
      expect(langParamFromUri(Uri.parse('https://x.app/#/home?lang=')), isNull);
      expect(langParamFromUri(Uri.parse('https://x.app/#/home')), isNull);
    });
  });

  group('resolveAppLocale: приоритет param > saved > system', () {
    test('param побеждает saved и system', () {
      expect(
        resolveAppLocale(
          paramCode: 'en',
          savedCode: 'ru',
          systemLocale: const Locale('ru'),
        ),
        const Locale('en'),
      );
    });

    test('без param — прежний порядок saved > system > ru', () {
      expect(
        resolveAppLocale(savedCode: 'en', systemLocale: const Locale('ru')),
        const Locale('en'),
      );
      expect(
        resolveAppLocale(systemLocale: const Locale('en', 'US')),
        const Locale('en'),
      );
      expect(resolveAppLocale(), const Locale('ru'));
    });

    test('невалидный param игнорируется', () {
      expect(
        resolveAppLocale(
          paramCode: 'fr',
          savedCode: 'en',
          systemLocale: const Locale('ru'),
        ),
        const Locale('en'),
      );
    });
  });
}
