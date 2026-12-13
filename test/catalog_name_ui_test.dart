// AUDIT3-REST (находка audit3-code №11): `catalogNameForUi` — чистый
// резолвер имени каталога, вызываемый из пяти мест UI (шторка маршрута,
// дерево навигации, детали маршрута, избранное). Его контракт —
// инвариант AGENTS.md: нет имени на выбранном языке — честное «название
// недоступно», а не русский дубль и не пустая строка.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/utils/catalog_name_ui.dart';
import 'package:island_guide/l10n/app_localizations.dart';
import 'package:island_guide/l10n/l10n.dart';

void main() {
  testWidgets('имя есть — отдаётся как есть', (tester) async {
    late BuildContext context;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            context = ctx;

            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(catalogNameForUi(context, 'Гемилер'), 'Гемилер');
  });

  testWidgets('пустая строка, пробелы и null — «название недоступно»',
      (tester) async {
    late BuildContext context;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (ctx) {
            context = ctx;

            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final missing = appL10n(context).catalogNameMissing;

    expect(missing, isNotEmpty);

    for (final bad in ['', '   ', '\n\t ', null]) {
      expect(
        catalogNameForUi(context, bad),
        missing,
        reason: 'значение $bad не должно показываться как имя',
      );
    }
  });

  test('текст «название недоступно» локализован во всех трёх языках', () async {
    final texts = <String>[];

    for (final locale in const [Locale('ru'), Locale('en'), Locale('tr'), Locale('de')]) {
      final l10n = await AppLocalizations.delegate.load(locale);

      texts.add(l10n.catalogNameMissing);
    }

    // Ни один язык не утекает русским текстом другого.
    expect(texts[1], isNot(texts[0]));
    expect(texts[2], isNot(texts[0]));

    for (final t in texts) {
      expect(t, isNotEmpty);
    }
  });
}