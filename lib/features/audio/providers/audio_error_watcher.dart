import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../core/widgets/app_snack_bar.dart';
import '../../../core/utils/logger.dart';
import '../../../l10n/l10n.dart';
import 'audio_player_provider.dart';

/// Глобальный слушатель ошибок плеера (H2 аудита audio-слоя): тихий
/// отказ загрузки следующего предложения посегментного трека уходит в
/// снекбар с локализованным текстом и действием «Повторить» — раньше
/// ошибка была только в логе, а трек молча «доигрывался до конца».
///
/// KeepAlive-провайдер читается один раз при старте приложения
/// (`island_guide_app`) и живёт всю сессию: событие обязано дойти и от
/// автогида, и от мини-плеера, и от карточки на странице точки — не
/// только от видимого виджета плеера.
final audioErrorWatcherProvider = StreamProvider<void>((ref) {
  final service = ref.read(audioPlayerServiceProvider);

  final controller = StreamController<void>.broadcast();

  void showErrorWith(BuildContext context) {
    final l10n = appL10n(context);

    showAppSnackBar(
      context,
      l10n.playError,
      actionLabel: l10n.retry,
      onAction: () => service.retryCurrentSentence(),
      // N-F8: skipCurrentSentence был недоступен из UI — добавляем
      // «Пропустить» рядом с «Повторить».
      secondaryActionLabel: l10n.skipSentence,
      secondaryOnAction: () => service.skipCurrentSentence(),
      duration: const Duration(seconds: 6),
    );
  }

  // Сколько раз подряд пробуем показать снекбар без root-контекста,
  // прежде чем сдаться (событие не теряется молча).
  var retryCount = 0;
  const maxRetries = 5;

  void showError() {
    // Снекбар — через root-навигатор: ошибка может прилететь на любом
    // экране (автогид на карте, мини-плеер поверх модальной шторки).
    final context = AppRouter.rootNavigatorContext;

    if (context == null || !context.mounted) {
      // N-F8: без root-контекста ошибка не должна теряться молча —
      // пробуем на следующих кадрах (до maxRetries раз).
      if (retryCount >= maxRetries) {
        AppLogger.warning(
          '[AudioErrorWatcher] root-контекст недоступен — снекбар не показан',
        );
        retryCount = 0;
        return;
      }
      retryCount++;
      WidgetsBinding.instance.addPostFrameCallback((_) => showError());
      return;
    }

    retryCount = 0;
    showErrorWith(context);
  }

  final sub = service.errorStream.listen((error) {
    showError();

    controller.add(null);
  });

  ref.onDispose(() {
    sub.cancel();
    controller.close();
  });

  return controller.stream;
});
