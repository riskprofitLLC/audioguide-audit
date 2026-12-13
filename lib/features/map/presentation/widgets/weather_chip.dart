import 'package:flutter/material.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../l10n/l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets/floating_pill.dart';
import '../../../../features/weather/models/weather.dart';

/// Чип погоды на карте (П7, 16-й проход): тап-цель 44, язык
/// плавающих пилюль карты (радиус pill, «стекло» + floating-тень)
/// — как плашка статуса геолокации. На узких экранах ветер/волна
/// сворачиваются
/// в иконки с числом, без текстовых подписей.
class WeatherChip extends StatelessWidget {
  const WeatherChip({
    super.key,
    required this.weather,
    required this.onTap,
    this.narrow = false,
  });

  final LocationWeather weather;

  final VoidCallback onTap;

  /// Узкий экран: ветер/волна — иконки с числом, без «м/с»/«м».
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    final l10n = appL10n(context);

    final glyph = weatherGlyphL10n(l10n, weather.weatherCode);

    final summary = l10n.weatherSummary(
          weather.temperature.round(),
          weather.windSpeed.round(),
        ) +
        (weather.waveHeight != null
            ? l10n.weatherSummaryWave(weather.waveHeight!.toStringAsFixed(1))
            : '');

    // D2: каркас — FloatingPill («стекло» + floating-тень,
    // тап-цель 44). Ведущий элемент — глиф погоды с температурой.
    return FloatingPill(
      tone: FloatingPillTone.neutral,
      onTap: onTap,
      semanticsLabel: summary,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            glyph.icon,
            size: 16,
            color: palette.info,
          ),
          const SizedBox(width: 7),
          Text(
            '${weather.temperature.round()}°',
            style: theme.textTheme.labelSmall?.copyWith(
              color: palette.info,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      gap: 10,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CompactStat(
            icon: LucideIcons.wind,
            // N19 аудита #3: единицы из ARB (weatherMs), не хардкод « м/с».
            value: narrow
                ? '${weather.windSpeed.round()}'
                : l10n.weatherMs(weather.windSpeed.round()),
          ),
          if (weather.waveHeight != null) ...[
            const SizedBox(width: AppSpace.xs),
            _CompactStat(
              icon: LucideIcons.waves,
              value: narrow
                  ? weather.waveHeight!.toStringAsFixed(1)
                  : l10n.weatherM(weather.waveHeight!.toStringAsFixed(1)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Иконка-статистика чипа: иконка + компактное значение.
class _CompactStat extends StatelessWidget {
  const _CompactStat({required this.icon, required this.value});

  final IconData icon;

  final String value;

  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 13,
          color: palette.onSurfaceMuted,
        ),
        const SizedBox(width: 3),
        Text(
          value,
          style: AppText.label.copyWith(
            color: palette.onSurfaceMuted,
          ),
        ),
      ],
    );
  }
}

/// Строка прогноза на день (шторка погоды, П7/B3): компактная
/// двухстрочная вёрстка — помещается на 360 px при textScale 1.6,
/// шкала температуры мин–макс, полный Semantics на строку.
class WeatherForecastRow extends StatelessWidget {
  const WeatherForecastRow({
    super.key,
    required this.day,
    required this.isToday,
  });

  final DailyWeather day;

  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    final l10n = appL10n(context);

    final glyph = weatherGlyphL10n(l10n, day.weatherCode);

    final label = isToday ? l10n.today : _weekdayLabel(l10n, day.date);

    final condition = glyph.label +
        (day.precipitationProbability > 0
            ? l10n.forecastPrecipSuffix(day.precipitationProbability)
            : '');

    final min = day.minTemperature;
    final max = day.maxTemperature;

    final sunriseTime = isoTimeOfDay(day.sunrise);

    final sunsetTime = isoTimeOfDay(day.sunset);

    // Колонка дня растёт с textScale: при 1.6 время восхода
    // («07:18» с иконкой) не влезает в фиксированные 84 px.
    final textScale =
        MediaQuery.textScalerOf(context).scale(12) / 12;

    final labelWidth = 84.0 * textScale.clamp(1.0, 1.6);

    // параметры gen-l10n идут в алфавитном порядке плейсхолдеров
    final semantics = l10n.forecastSemantics(
          condition,
          label,
          max.round(),
          min.round(),
          day.maxWindSpeed.round(),
        ) +
        (day.maxWindGusts != null
            ? l10n.forecastSemanticsGusts(day.maxWindGusts!.round())
            : '') +
        (sunriseTime != null ? l10n.forecastSemanticsSunrise(sunriseTime) : '') +
        (sunsetTime != null ? l10n.forecastSemanticsSunset(sunsetTime) : '');

    return Semantics(
      container: true,
      label: semantics,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: labelWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: palette.onSurface.withValues(alpha: 0.8),
                    ),
                  ),
                  // Восход/закат дня: Wrap — при textScale кластеры
                  // переносятся строкой, а не рвут колонку.
                  if (sunriseTime != null || sunsetTime != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 2,
                        children: [
                          if (sunriseTime != null)
                            _SunTime(
                              icon: LucideIcons.sunrise,
                              time: sunriseTime,
                            ),
                          if (sunsetTime != null)
                            _SunTime(
                              icon: LucideIcons.sunset,
                              time: sunsetTime,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              glyph.icon,
              size: 18,
              color: palette.info,
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          condition,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.onSurfaceMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.xs),
                      // FittedBox-время (паттерн A7/B5 9-го прохода):
                      // при textScale 1.6 на узких не переполняет.
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '+${max.round()}° / +${min.round()}°',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color:
                                    palette.onSurface.withValues(alpha: 0.8),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  // Визуальная шкала температуры (B3): тонкая
                  // полоса мин–макс в общем диапазоне прогноза.
                  _TempScaleBar(min: min, max: max),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            Icon(
              LucideIcons.wind,
              size: 13,
              color: palette.onSurfaceMuted,
            ),
            const SizedBox(width: 3),
            Text(
              '${day.maxWindSpeed.round()}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.onSurfaceMuted,
              ),
            ),
            // Порывы дня — рядом со средним максимумом (21-й
            // проход): именно они решают, идти ли на воду.
            if (day.maxWindGusts != null) ...[
              const SizedBox(width: 5),
              Icon(
                LucideIcons.windArrowDown,
                size: 12,
                color: palette.onSurfaceMuted,
              ),
              const SizedBox(width: 2),
              Text(
                '${day.maxWindGusts!.round()}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.onSurfaceMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _weekdayLabel(AppLocalizations l10n, String date) {
    final parsed = DateTime.tryParse(date);

    if (parsed == null) {
      return date;
    }

    // Завтра — читабельнее дня недели (прогноз короткий).
    final tomorrow = DateTime.now().add(const Duration(days: 1));

    if (parsed.year == tomorrow.year &&
        parsed.month == tomorrow.month &&
        parsed.day == tomorrow.day) {
      return l10n.tomorrow;
    }

    return switch (parsed.weekday) {
      1 => l10n.weekdayMon,
      2 => l10n.weekdayTue,
      3 => l10n.weekdayWed,
      4 => l10n.weekdayThu,
      5 => l10n.weekdayFri,
      6 => l10n.weekdaySat,
      _ => l10n.weekdaySun,
    };
  }
}

/// Мини-кластер времени солнца в колонке дня строки прогноза.
class _SunTime extends StatelessWidget {
  const _SunTime({required this.icon, required this.time});

  final IconData icon;

  final String time;

  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 10, color: palette.onSurfaceMuted),
        const SizedBox(width: 2),
        Text(
          time,
          style: AppText.label.copyWith(
            color: palette.onSurfaceMuted,
          ),
        ),
      ],
    );
  }
}

/// Тонкая полоса температуры дня внутри общего диапазона
/// прогноза (B3): заливка от min до max, фон — sand.
class _TempScaleBar extends StatelessWidget {
  const _TempScaleBar({required this.min, required this.max});

  final double min;

  final double max;

  /// Диапазон шкалы: фикс по физике прогноза побережья.
  static const double _scaleLow = 5;
  static const double _scaleHigh = 45;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    final left = ((min - _scaleLow) / (_scaleHigh - _scaleLow))
        .clamp(0.0, 1.0);

    final right = ((max - _scaleLow) / (_scaleHigh - _scaleLow))
        .clamp(0.0, 1.0);

    return SizedBox(
      height: 4,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;

          if (width <= 0) {
            return const SizedBox.shrink();
          }

          return Stack(
            children: [
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: palette.sand,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                ),
              ),
              Positioned(
                left: width * left,
                width: (width * (right - left)).clamp(4.0, width),
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    color: palette.info,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
