import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets.dart';
import '../../../../l10n/l10n.dart';
import '../../providers/language_pack_provider.dart';

/// Неблокирующий notice о докачке языкового pack'а.
///
/// Виден, пока [pendingLocaleProvider] не null: пользователь выбрал
/// язык, pack которого ещё не готов — UI остаётся на текущей локали,
/// а когда pack появится локально, язык применится автоматически
/// ([languagePackWatcherProvider]).
///
/// N20: если скачка упала — [LanguagePackFailed] и error-баннер с
/// сообщением (офлайн-вариант, когда нет сети) и кнопкой «Повторить»,
/// которая перезапускает [bootstrapContentPackProvider] через
/// [requestAppLocaleProvider]. Статус downloading — прежний info-баннер.
class LanguagePackNotice extends ConsumerWidget {
  const LanguagePackNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingLocaleProvider);

    if (pending == null) {
      return const SizedBox.shrink();
    }

    final l10n = appL10n(context);

    final name = switch (pending.languageCode) {
      'en' => l10n.languageEn,
      'tr' => l10n.languageTr,
      'de' => l10n.languageDe,
      _ => l10n.languageRu,
    };

    final status = ref.watch(languagePackStatusProvider(pending));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.xs),
        if (status is LanguagePackFailed)
          NoticeBanner(
            variant: NoticeBannerVariant.error,
            icon: status.offline
                ? LucideIcons.wifiOff
                : (status.stale
                    ? LucideIcons.refreshCw
                    : (status.storage ? LucideIcons.save : LucideIcons.cloudOff)),
            title: l10n.langPackErrorTitle,
            message: status.stale
                ? l10n.langPackStaleMessage(name)
                : (status.offline
                    ? l10n.langPackOfflineMessage(name)
                    : (status.storage
                        ? l10n.langPackStorageMessage(name)
                        : l10n.langPackErrorMessage(name))),
            footer: SizedBox(
              height: 44,
              child: TextButton.icon(
                key: const ValueKey('lang-pack-retry'),
                onPressed: () => ref.read(requestAppLocaleProvider)(pending),
                icon: const Icon(LucideIcons.refreshCw, size: 16),
                // LANG-LOAD: пак обновлён на сервере — действие называется
                // «Обновить», а не слепое «Повторить».
                label: Text(status.stale ? l10n.refresh : l10n.retry),
              ),
            ),
          )
        else
          NoticeBanner(
            variant: NoticeBannerVariant.info,
            icon: LucideIcons.cloudDownload,
            title: l10n.langPackNoticeTitle,
            message: l10n.langPackNoticeMessage(name),
          ),
      ],
    );
  }
}
