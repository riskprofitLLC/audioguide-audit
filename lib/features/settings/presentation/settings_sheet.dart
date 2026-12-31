import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../l10n/l10n.dart';
import '../../../app/overlay_tracker.dart';
import '../../../app/theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/widgets.dart';
import '../../../core/widgets/single_modal_dialog.dart';
import '../../favorites/providers/favorites_providers.dart';
import '../providers/language_pack_provider.dart';
import '../providers/locale_provider.dart';
import '../providers/settings_providers.dart';
import 'widgets/language_pack_notice.dart';
import 'widgets/offline_audio_card.dart';

/// Открывает шторку настроек (P1-7).
///
/// B2 (10-й проход): каркас — единый AppBottomSheet (ручка,
/// шапка с заголовком, радиус, регистрация в modalSheetOpenCount
/// — пилюля мини-плеера, живущая НАД Navigator'ом, не висит
/// поверх нижних карточек шторки).
Future<void> showSettingsSheet(BuildContext context) {
  // Флаг открытия (S2): пункт «Настройки» капсулы подсвечивается,
  // пока шторка жива, откуда бы её ни открыли.
  settingsSheetOpen.value = true;

  try {
    return showAppBottomSheet(
      context,
      title: appL10n(context).settingsTitle,
      builder: (context) => const SettingsSheet(),
    ).whenComplete(() {
      settingsSheetOpen.value = false;
    });
  } catch (_) {
    settingsSheetOpen.value = false;
    rethrow;
  }
}

/// Тело шторки настроек: автогид, избранное, «О приложении»
/// (каркас — AppBottomSheet).
///
/// Открывается из вкладки «Избранное» (иконка в AppBar) и со
/// строки «Настройки» внизу главной.
class SettingsSheet extends ConsumerWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    final l10n = appL10n(context);

    final autoGuide = ref.watch(autoGuideModeProvider);

    final themeMode = ref.watch(themeModeProvider);

    final locale = ref.watch(localeProvider);

    // Каркас (ручка/шапка/скролл с нижним отступом над капсулой)
    // — единый AppBottomSheet; здесь только контент.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
                _SettingsSectionHeader(title: l10n.settingsSectionGeneral),
                // Язык интерфейса (l10n-фундамент): ru — дефолт,
                // en — pack; выбор персистится в `app_locale`.
                AppCard(
                  padding: const EdgeInsets.all(AppSpace.m),
                  child: Semantics(
                    container: true,
                    label: l10n.languageSemantics,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ExcludeSemantics(
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: palette.sandLight,
                                  borderRadius: BorderRadius.circular(AppRadius.block),
                                ),
                                child: Icon(
                                  LucideIcons.languages,
                                  size: 16,
                                  color: palette.info,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpace.s),
                            Expanded(
                              child: Text(
                                l10n.languageTitle,
                                style: AppText.chip.copyWith(
                                  color: palette.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.xs),
                        for (final (loc, label) in [
                          (const Locale('ru'), l10n.languageRu),
                          (const Locale('en'), l10n.languageEn),
                          (const Locale('tr'), l10n.languageTr),
                          (const Locale('de'), l10n.languageDe),
                        ])
                          RadioRowTile(
                            semanticLabel: l10n.languageModeSemantics(label),
                            label: label,
                            hint: '',
                            selected: locale == loc,
                            // Pack готов — язык применяется сразу;
                            // нет — pending + notice ниже, язык
                            // применится, когда pack докачается.
                            onSelect: () =>
                                ref.read(requestAppLocaleProvider)(loc),
                          ),
                        const LanguagePackNotice(),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpace.m),

                // Тема оформления (D3, замечание Sonnet):
                // светлая / системная / тёмная. Ночная тема
                // включается ТОЛЬКО этим переключателем —
                // автоматически приложение не темнеет.
                AppCard(
                  padding: const EdgeInsets.all(AppSpace.m),
                  child: Semantics(
                    container: true,
                    label: l10n.themeSemantics,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ExcludeSemantics(
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: palette.sandLight,
                                  borderRadius: BorderRadius.circular(AppRadius.block),
                                ),
                                child: Icon(
                                  LucideIcons.moon,
                                  size: 16,
                                  color: palette.info,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpace.s),
                            Expanded(
                              child: Text(
                                l10n.themeTitle,
                                style: AppText.chip.copyWith(
                                  color: palette.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.themeDesc,
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.4,
                            color: palette.onSurfaceMuted,
                          ),
                        ),
                        const SizedBox(height: AppSpace.xs),
                        for (final (mode, label, hint) in [
                          (
                            ThemeMode.light,
                            l10n.themeLight,
                            l10n.themeLightHint,
                          ),
                          (
                            ThemeMode.system,
                            l10n.themeSystem,
                            l10n.themeSystemHint,
                          ),
                          (
                            ThemeMode.dark,
                            l10n.themeDark,
                            l10n.themeDarkHint,
                          ),
                        ])
                          RadioRowTile(
                            semanticLabel: l10n.themeModeSemantics(label),
                            label: label,
                            hint: hint,
                            selected: themeMode == mode,
                            onSelect: () => ref
                                .read(themeModeProvider.notifier)
                                .setMode(mode),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpace.m),
                _SettingsSectionHeader(title: l10n.settingsSectionGuide),

        // Автогид (P1-6/B5.4): режимы «Всегда / Предлагать /
        // Выключен». По умолчанию «Предлагать» — не
        // перебивает начатый вручную трек, а предлагает.
                AppCard(
                  padding: const EdgeInsets.all(AppSpace.m),
                  // MergeSemantics НЕ нужен: каждая строка режима —
                  // свой узел Semantics (container) с состоянием
                  // выбора; общий merge убивал бы их различие.
                  child: Semantics(
                    container: true,
                    label: l10n.autoGuideSemantics,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ExcludeSemantics(
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: palette.sandLight,
                                    borderRadius: BorderRadius.circular(AppRadius.block),
                                  ),
                                  child: Icon(
                                    LucideIcons.audioLines,
                                    size: 16,
                                    color: palette.info,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpace.s),
                              Expanded(
                                child: Text(
                                  l10n.autoGuideTitle,
                                  style: AppText.chip.copyWith(
                                    color: palette.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.autoGuideDesc,
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 1.4,
                              color: palette.onSurfaceMuted,
                            ),
                          ),
                          const SizedBox(height: AppSpace.xs),
                          for (final (mode, label, hint) in [
                            (
                              AutoGuideMode.always,
                              l10n.autoGuideAlways,
                              l10n.autoGuideAlwaysHint,
                            ),
                            (
                              AutoGuideMode.suggest,
                              l10n.autoGuideSuggest,
                              l10n.autoGuideSuggestHint,
                            ),
                            (
                              AutoGuideMode.off,
                              l10n.autoGuideOff,
                              l10n.autoGuideOffHint,
                            ),
                          ])
                            RadioRowTile(
                              semanticLabel: l10n.autoGuideModeSemantics(label),
                              label: label,
                              hint: hint,
                              selected: autoGuide == mode,
                              onSelect: () => ref
                                  .read(autoGuideModeProvider.notifier)
                                  .setMode(mode),
                            ),
                        ],
                      ),
                  ),
                ),
                const SizedBox(height: AppSpace.m),
                _SettingsSectionHeader(title: l10n.settingsSectionData),

                // Избранное (переехало из AppBar: P1-7).
                AppCard(
                  padding: const EdgeInsets.all(AppSpace.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.favoritesSectionTitle,
                        style: AppText.chip.copyWith(
                          color: palette.onSurface,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      OutlinedButton.icon(
                        onPressed: () => _confirmClear(context, ref),
                        icon: const Icon(LucideIcons.trash2, size: 16),
                        label: Text(l10n.clearFavorites),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.m),

                // Офлайн-аудио (TASK E1): сколько файлов в кеше и
                // кнопка «Скачать всё».
                const OfflineAudioCard(),
                const SizedBox(height: AppSpace.m),

                // Недавние объекты поиска (P2, 6-й проход).
                AppCard(
                  padding: const EdgeInsets.all(AppSpace.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.recentsTitle,
                        style: AppText.chip.copyWith(
                          color: palette.onSurface,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        l10n.recentsDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.4,
                          color: palette.onSurfaceMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      OutlinedButton.icon(
                        onPressed: () => ref
                            .read(recentItemsProvider.notifier)
                            .clear(),
                        icon: const Icon(LucideIcons.history, size: 16),
                        label: Text(l10n.clearRecents),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.m),
                _SettingsSectionHeader(title: l10n.settingsSectionAbout),

                // О приложении и лицензии данных (P1-7).
                AppCard(
                  padding: const EdgeInsets.all(AppSpace.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.aboutAppTitle,
                        style: AppText.chip.copyWith(
                          color: palette.onSurface,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        l10n.aboutAppDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.45,
                          color: palette.onSurfaceMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        l10n.mapDataLicense,
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.45,
                          color: palette.onSurfaceMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.voiceWeather,
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.45,
                          color: palette.onSurfaceMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      // Версия приложения — стандарт из двух цифр
                      // («1.0»), см. AppConstants.appVersion.
                      Text(
                        l10n.appVersion(AppConstants.appVersion),
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.45,
                          color: palette.onSurfaceMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.m),
              ],
    );
  }

  void _confirmClear(BuildContext context, WidgetRef ref) {
    // TASK V/R2c: диалог из шторки — вложенная поверхность:
    // своя шторка настроек остаётся открытой (цепочка предков),
    // а чужая открытая поверхность гасится.
    showSingleModalDialog<void>(
      context,
      builder: (dialogContext) => AlertDialog(
        title: Text(appL10n(context).clearFavoritesTitle),
        content:
            Text(appL10n(context).clearFavoritesContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(appL10n(context).cancel),
          ),
          FilledButton(
            onPressed: () {
              ref.read(favoritesControllerProvider.notifier).clearAll();

              Navigator.of(dialogContext).pop();

              // Обычный Navigator.pop, а не go_router: шторка лежит
              // в ближайшем навигаторе (в приложении — шелл-ветка),
              // его и закрываем без привязки к роутеру.
              Navigator.of(context).pop();
            },
            child: Text(appL10n(context).clear),
          ),
        ],
      ),
    );
  }
}

/// Заголовок группы карточек в шторке настроек.
class _SettingsSectionHeader extends StatelessWidget {
  const _SettingsSectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpace.xs,
        right: AppSpace.xs,
        bottom: AppSpace.xs,
      ),
      child: Text(
        title.toUpperCase(),
        style: AppText.eyebrow.copyWith(color: palette.onSurfaceMuted),
      ),
    );
  }
}
