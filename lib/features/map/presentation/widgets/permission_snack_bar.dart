import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../l10n/l10n.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../gps/services/location_gateway.dart';

/// Подсказка «как включить геолокацию» для статуса отказа
/// (вынесена из MapWidget в тестируемый модуль, 13-й проход).
///
/// На web кнопка «Настройки» через geolocator — тихое ничто
/// (у geolocator_web НЕТ openAppSettings): вместо неё — шторка
/// с шагами браузера. На native — прежние SnackBar'ы с прямым
/// переходом в системные настройки приложения.
void showLocationPermissionHint(
  BuildContext context,
  LocationPermissionStatus status, {
  VoidCallback? onRetry,
}) {
  if (status == LocationPermissionStatus.granted) {
    return;
  }

  final l10n = appL10n(context);

  // coverage:ignore-start
  if (kIsWeb) {
    // Браузер: разрешение меняется в настройках сайта —
    // системного диалога «Настройки» тут не существует.
    // prompt (denied) — запрос можно показать снова кнопкой.
    showWebLocationHelpSheet(
      context,
      serviceOff: status == LocationPermissionStatus.serviceOff,
      promptPending: status == LocationPermissionStatus.denied,
      insecure: status == LocationPermissionStatus.insecureContext,
      onRetry: onRetry,
    );
    return;
  }
  // coverage:ignore-end

  switch (status) {
    // Зависший канал — честный текст, а не «нет доступа» (A11).
    case LocationPermissionStatus.unknown:
      showAppSnackBar(
        context,
        l10n.geoCheckFailed,
        // Б14, замечание Sonnet: кнопка без обработчика — обман;
        // «Повторить» показываем, только если есть onRetry.
        actionLabel: onRetry != null ? l10n.retry : null,
        onAction: onRetry,
      );

    case LocationPermissionStatus.deniedForever:
      showAppSnackBar(
        context,
        l10n.geoDeniedForeverBody,
        actionLabel: l10n.navSettings,
        onAction: () => Geolocator.openAppSettings(),
      );

    case LocationPermissionStatus.serviceOff:
      showAppSnackBar(
        context,
        l10n.geoServiceOffBody,
        actionLabel: l10n.navSettings,
        onAction: () => Geolocator.openLocationSettings(),
      );

    // insecureContext — web-only; на native сюда не попадает
    // (обрабатывается веткой kIsWeb выше), объединён с denied
    // ради полноты switch.
    case LocationPermissionStatus.denied:
    case LocationPermissionStatus.insecureContext:
      // A10 (17-й проход): раньше «тупик» — сообщение без единого
      // действия; повторный запрос на native всегда возможен.
      showAppSnackBar(
        context,
        l10n.geoNoAccess,
        // Б14: без обработчика кнопку не рисуем (Б14, Sonnet).
        actionLabel: onRetry != null ? l10n.retry : null,
        onAction: onRetry,
      );

    case LocationPermissionStatus.granted:
      break;
  }
}

/// Шторка «Как включить геолокацию» (web): шаги браузера —
/// geolocator_web не умеет ни openAppSettings, ни открытие
/// настроек сайта, ведём пользователя словами.
Future<void> showWebLocationHelpSheet(
  BuildContext context, {
  bool serviceOff = false,
  bool promptPending = false,
  bool insecure = false,
  VoidCallback? onRetry,
}) {
  final l10n = appL10n(context);

  return showAppBottomSheet(
    context,
    title: l10n.webHelpTitle,
    maxHeightFactor: 0.7,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            insecure
                ? l10n.webHelpInsecure
                : promptPending
                ? l10n.webHelpPromptPending
                : l10n.webHelpDenied,
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.5,
              color: AppPalette.of(context).onSurfaceMuted,
            ),
          ),

          // Запрос можно показать снова — кнопка повтора.
          if (promptPending && onRetry != null) ...[
            const SizedBox(height: AppSpace.xs),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(sheetContext).pop();

                onRetry();
              },
              icon: const Icon(LucideIcons.locateFixed, size: 16),
              label: Text(l10n.webHelpAsk),
            ),
            const SizedBox(height: AppSpace.s),
          ],

          // Разрешение меняли в настройках браузера — даём
          // перепроверить состояние без перезагрузки страницы
          // (B3, 17-й проход).
          if (!promptPending && onRetry != null) ...[
            const SizedBox(height: AppSpace.xs),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(sheetContext).pop();

                onRetry();
              },
              icon: const Icon(LucideIcons.refreshCw, size: 16),
              label: Text(l10n.webHelpRecheck),
            ),
            const SizedBox(height: AppSpace.s),
          ],
          const SizedBox(height: AppSpace.s),
          if (!promptPending)
            _HelpStep(
              icon: LucideIcons.lock,
              text: l10n.webHelpChrome,
            ),
          _HelpStep(
            icon: LucideIcons.compass,
            text: l10n.webHelpSafari,
          ),
          _HelpStep(
            icon: LucideIcons.refreshCw,
            text: l10n.webHelpReload,
          ),
          if (serviceOff) ...[
            const SizedBox(height: AppSpace.s),
            Text(
              l10n.webHelpServiceOff,
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.45,
                color: AppPalette.of(context).onSurfaceMuted,
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Шторка «Почему молчит автогид» (B5, 18-й проход): грубая
/// точность GPS затянулась — автогид с ней не работает (гейт
/// точности вотчера), объясняем порог и что делать.
Future<void> showAutoguideAccuracyHelpSheet(
  BuildContext context, {
  double? accuracyMeters,
}) {
  final l10n = appL10n(context);

  return showAppBottomSheet(
    context,
    title: l10n.autoguideHelpTitle,
    maxHeightFactor: 0.55,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            accuracyMeters == null
                ? l10n.autoguideHelpGpsRough
                : l10n.autoguideHelpAccuracy(accuracyMeters.round()),
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.5,
              color: AppPalette.of(context).onSurfaceMuted,
            ),
          ),
          const SizedBox(height: AppSpace.s),
          _HelpStep(
            icon: LucideIcons.trees,
            text: l10n.autoguideHelpOutdoors,
          ),
          _HelpStep(
            icon: LucideIcons.compass,
            text: l10n.autoguideHelpWait,
          ),
          _HelpStep(
            icon: LucideIcons.mapPin,
            text: l10n.autoguideHelpCircle,
          ),
          const SizedBox(height: AppSpace.s),
          Text(
            l10n.autoguideHelpManual,
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.5,
              color: AppPalette.of(context).onSurfaceMuted,
            ),
          ),
        ],
      );
    },
  );
}

class _HelpStep extends StatelessWidget {
  const _HelpStep({required this.icon, required this.text});

  final IconData icon;

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppPalette.of(context).info),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                height: 1.5,
                color:
                    AppPalette.of(context).onSurface
                        .withValues(alpha: 0.87),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
