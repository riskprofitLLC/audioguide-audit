/// Компактный переключатель языка админ-панели «RU | EN» — в шапке
/// редактора виден без прокрутки.
///
/// TASK ADMIN-UI-RU-ONLY (решение владельца 02.12.2026): переключатель
/// управляет языком КОНТЕНТА (заголовки локаций, статьи, предложения,
/// аудио, выделения) через общую [localeProvider]; интерфейс админки
/// ВСЕГДА русский и этой локалью не зависит (см. `AdminRuLocale`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets/app_chip.dart';
import '../admin_ru_locale.dart';
import '../../../settings/providers/locale_provider.dart';

class AdminLanguageSwitcher extends ConsumerWidget {
  const AdminLanguageSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = adminUiL10n();

    final locale = ref.watch(localeProvider);

    Widget chip(String code) {
      final selected = locale.languageCode == code;

      return AppChip(
        key: Key('admin-lang-$code'),
        label: code.toUpperCase(),
        // ADD-TURKISH: три чипа в тесной шапке редактора — отступы
        // уменьшены, высота и тап-цель 44 прежние.
        compact: true,
        selected: selected,
        semanticLabel: l10n.adminLangSemantics(code.toUpperCase()),
        onTap: () =>
            ref.read(localeProvider.notifier).setLocale(Locale(code)),
      );
    }

    // Подпись говорит прямо: переключается КОНТЕНТ, интерфейс админки
    // всегда русский (TASK ADMIN-UI-RU-ONLY).
    return Semantics(
      container: true,
      label: l10n.adminLangContentLabel,
      child: Tooltip(
        message: l10n.adminLangContentHint,
        // ADD-TURKISH: три чипа языков контента в тесной шапке редактора —
        // подпись мельче и отступы tighter (AppChip.compact), высота и
        // тап-цель 44 прежние. Ширина ряда не должна вырастать против
        // прежних двух чипов иначе прячет режимы в прокручиваемой части.
        child: Row(
          key: const Key('admin-language-switcher'),
          mainAxisSize: MainAxisSize.min,
          children: [
            chip('ru'),
            const SizedBox(width: AppSpace.xs / 4),
            chip('en'),
            const SizedBox(width: AppSpace.xs / 4),
            chip('tr'),
            const SizedBox(width: AppSpace.xs / 4),
            chip('de'),
          ],
        ),
      ),
    );
  }
}
