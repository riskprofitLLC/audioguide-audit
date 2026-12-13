// Ruda 700 — ЕДИНСТВЕННЫЙ шрифт приложения (решение владельца, 03.12.2026,
// сменил Caveat): все токены AppText и вся textTheme темы (светлая и тёмная)
// резолвятся в 'Ruda'; страж следит, что в lib/app не осталось
// 'Prata'/'Manrope'.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/settings/presentation/settings_sheet.dart';

void main() {
  test('AppText: все токены резолвятся в Ruda', () {
    const tokens = <String, TextStyle>{
      'display': AppText.display,
      'h1': AppText.h1,
      'h2': AppText.h2,
      'h3': AppText.h3,
      'bodyL': AppText.bodyL,
      'body': AppText.body,
      'caption': AppText.caption,
      'button': AppText.button,
      'eyebrow': AppText.eyebrow,
      'eyebrowMuted': AppText.eyebrowMuted,
      'badge': AppText.badge,
      'meta': AppText.meta,
      'headline': AppText.headline,
      'sectionTitle': AppText.sectionTitle,
      'chip': AppText.chip,
      'label': AppText.label,
      'cardTitle': AppText.cardTitle,
    };

    for (final entry in tokens.entries) {
      expect(entry.value.fontFamily, 'Ruda',
          reason: 'AppText.${entry.key} должен быть Ruda');
    }
  });

  test('тема: вся textTheme и AppBar — Ruda (светлая и тёмная)', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final textTheme = theme.textTheme;
      final resolved = <String, TextStyle?>{
        'displayLarge': textTheme.displayLarge,
        'displayMedium': textTheme.displayMedium,
        'displaySmall': textTheme.displaySmall,
        'headlineLarge': textTheme.headlineLarge,
        'headlineMedium': textTheme.headlineMedium,
        'headlineSmall': textTheme.headlineSmall,
        'titleLarge': textTheme.titleLarge,
        'titleMedium': textTheme.titleMedium,
        'titleSmall': textTheme.titleSmall,
        'bodyLarge': textTheme.bodyLarge,
        'bodyMedium': textTheme.bodyMedium,
        'bodySmall': textTheme.bodySmall,
        'labelLarge': textTheme.labelLarge,
        'labelMedium': textTheme.labelMedium,
        'labelSmall': textTheme.labelSmall,
      };
      for (final entry in resolved.entries) {
        expect(entry.value?.fontFamily, 'Ruda',
            reason: 'textTheme.${entry.key} должен быть Ruda');
      }
      expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'Ruda');
    }
  });

  test('страж: в lib/app нет ссылок на Prata/Manrope', () {
    final appDir = Directory('lib/app');
    final offenders = <String>[];
    for (final file in appDir.listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final content = file.readAsStringSync();
      for (final banned in ["'Prata'", "'Manrope'", 'Prata', 'Manrope']) {
        if (content.contains(banned)) {
          offenders.add('${file.path}: $banned');
        }
      }
    }
    expect(offenders, isEmpty,
        reason: 'в lib/app остались старые шрифты: $offenders');
  });

  testWidgets('шторка настроек: рендеренные Text — Ruda', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showSettingsSheet(context),
                  child: const Text('открыть'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    expect(find.text('Автогид'), findsOneWidget);

    // Все Text внутри открытой шторки рендерятся шрифтом Ruda
    // (стиль резолвится через DefaultTextStyle → RenderParagraph).
    final sheetTexts = find.descendant(
      of: find.byType(SettingsSheet),
      matching: find.byType(Text),
    );
    expect(sheetTexts, findsWidgets);
    for (var i = 0; i < tester.widgetList(sheetTexts).length; i++) {
      final finder = sheetTexts.at(i);
      final paragraph = tester.renderObject<RenderParagraph>(finder);
      expect(paragraph.text.style?.fontFamily, 'Ruda',
          reason: 'Text "${tester.widget<Text>(finder).data}" не Ruda');
    }
  });
}
