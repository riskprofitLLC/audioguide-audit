import 'package:flutter/material.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../../l10n/l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets/floating_pill.dart';

/// Вариант плашки статуса геолокации (B3, 17-й проход;
/// lowAccuracy/signalLost — 18-й).
enum MapLocationStatus {
  /// Всё хорошо — плашки нет.
  none,

  /// Разрешение не выдано — можно запросить (системный диалог).
  noPermission,

  /// Отклонено навсегда — выход только через настройки приложения.
  deniedForever,

  /// Служба геолокации выключена на устройстве.
  serviceOff,

  /// Выдана только ПРИБЛИЗИТЕЛЬНАЯ геолокация (A13): точность
  /// 1–3 км, автогид молчит — предлагаем включить точную.
  reducedAccuracy,

  /// Трекинг активен, но GPS-фикса нет дольше 15 с — сигнал
  /// ищется (плашка снимается первым же фиксом).
  searchingSignal,

  /// Сигнал ПОТЕРЯН после первого фикса (B1, 18-й проход): 30 с
  /// без живого фикса — тоннель, помещение. Снимается фиксом.
  signalLost,

  /// Грубая точность затянулась (A11, 18-й проход): accuracy
  /// больше 100 м дольше 20 с — автогид с таким фиксом молчит,
  /// объясняем почему.
  lowAccuracy,
}

/// Единая плашка статуса геолокации на карте (B3, 17-й проход;
/// B5/B7, 18-й: анимация появления, палитра темы, точность).
///
/// Заменяет разрозненные SnackBar и мелкий чип: в левом верхнем
/// углу одна компактная пилюля в языке NearbySuggestPill/мини-
/// плеера (радиус pill, тень floating, значок в круге, тап-цель
/// ≥44). Показывает ТОЛЬКО статус — детали («как включить» в
/// настройках браузера, «почему молчит автогид») остаются в
/// шторке/SnackBar по тапу.
class MapLocationStatusPill extends StatelessWidget {

  const MapLocationStatusPill({
    super.key,
    required this.status,
    required this.onTap,
    this.accuracyMeters,
  });


  /// Показываемый статус (не [MapLocationStatus.none]).
  final MapLocationStatus status;


  /// Тап по плашке: действие зависит от статуса (запрос
  /// разрешения, шторка подсказки, разовая позиция).
  final VoidCallback onTap;


  /// Точность текущего фикса (для подписи «±N м» у lowAccuracy).
  final double? accuracyMeters;


  /// Подпись плашки (без динамической точности — для тестов и
  /// статусов, которым она не нужна).
  static String labelOf(AppLocalizations l10n, MapLocationStatus status) {

    switch (status) {

      case MapLocationStatus.none:
        return '';

      case MapLocationStatus.noPermission:
        return l10n.geoNoPermission;

      case MapLocationStatus.deniedForever:
        return l10n.geoOpenSettings;

      case MapLocationStatus.serviceOff:
        return l10n.geoEnableService;

      case MapLocationStatus.reducedAccuracy:
        return l10n.geoReducedAccuracy;

      case MapLocationStatus.searchingSignal:
        return l10n.geoSearching;

      case MapLocationStatus.signalLost:
        return l10n.geoSignalLost;

      case MapLocationStatus.lowAccuracy:
        return l10n.geoLowAccuracy;
    }
  }


  /// Семантика для скринридера по статусу (B5/B7).
  static String semanticsOf(AppLocalizations l10n, MapLocationStatus status) {

    switch (status) {

      case MapLocationStatus.none:
        return '';

      case MapLocationStatus.noPermission:
        return l10n.geoSemNoPermission;

      case MapLocationStatus.deniedForever:
        return l10n.geoSemDeniedForever;

      case MapLocationStatus.serviceOff:
        return l10n.geoSemServiceOff;

      case MapLocationStatus.reducedAccuracy:
        return l10n.geoSemReducedAccuracy;

      case MapLocationStatus.searchingSignal:
        return l10n.geoSemSearching;

      case MapLocationStatus.signalLost:
        return l10n.geoSemSignalLost;

      case MapLocationStatus.lowAccuracy:
        return l10n.geoSemLowAccuracy;
    }
  }


  /// Подпись с учётом текущей точности (lowAccuracy, B6).
  String _labelFor(AppLocalizations l10n) {

    if (status == MapLocationStatus.lowAccuracy &&
        accuracyMeters != null) {

      return l10n.geoAccuracyMeters(accuracyMeters!.round());
    }

    return labelOf(l10n, status);
  }


  /// Семантика с учётом текущей точности (B5).
  String _semanticsFor(AppLocalizations l10n) {

    if (status == MapLocationStatus.lowAccuracy &&
        accuracyMeters != null) {

      return l10n.geoSemAccuracyMeters(accuracyMeters!.round());
    }

    return semanticsOf(l10n, status);
  }


  @override
  Widget build(BuildContext context) {

    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    final label = _labelFor(appL10n(context));

    // D2: каркас — единый FloatingPill (радиус/тень/стекло/
    // семантика/тап-цель), тон — по статусу.
    return PointerInterceptor(
      child: FloatingPill(
        icon: _iconOf(status),
        tone: _toneOf(status),
        onTap: onTap,
        semanticsLabel: _semanticsFor(appL10n(context)),
        tooltip: label,
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: palette.onSurface,
            ),
          ),
        ),
      ),
    );
  }


  /// Тон пилюли по статусу (D2): потери/служба — сигнальный.
  FloatingPillTone _toneOf(MapLocationStatus status) {

    switch (status) {

      case MapLocationStatus.serviceOff:
      case MapLocationStatus.signalLost:
      case MapLocationStatus.lowAccuracy:
        return FloatingPillTone.warning;

      case MapLocationStatus.none:
      case MapLocationStatus.noPermission:
      case MapLocationStatus.deniedForever:
      case MapLocationStatus.reducedAccuracy:
      case MapLocationStatus.searchingSignal:
        return FloatingPillTone.info;
    }
  }


  IconData _iconOf(MapLocationStatus status) {

    switch (status) {

      case MapLocationStatus.noPermission:
        return LucideIcons.locateFixed;

      case MapLocationStatus.deniedForever:
        return LucideIcons.settings;

      case MapLocationStatus.serviceOff:
      case MapLocationStatus.searchingSignal:
        return LucideIcons.compass;

      case MapLocationStatus.reducedAccuracy:
        return LucideIcons.mapPin;

      case MapLocationStatus.signalLost:
        return LucideIcons.wifiOff;

      case MapLocationStatus.lowAccuracy:
        return LucideIcons.signalLow;

      case MapLocationStatus.none:
        return LucideIcons.locateFixed;
    }
  }
}
