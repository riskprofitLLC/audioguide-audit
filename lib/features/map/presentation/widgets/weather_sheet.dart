import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../l10n/l10n.dart';
import '../../../../core/utils/format.dart';
import '../../../../features/weather/models/weather.dart';
import 'weather_chip.dart';

/// Тело шторки «Погода на побережье» (21-й проход): полный
/// срез данных Open-Meteo — «сейчас» (порывы, влажность,
/// давление, облачность, УФ, осадки), море (волна с периодом
/// и направлением, зыбь, температура воды) и прогноз на 3 дня.
///
/// Каркас (ручка/шапка/скролл) — `showAppBottomSheet`, этот
/// виджет — только контент.
class WeatherSheet extends StatelessWidget {
  const WeatherSheet({super.key, required this.weather});

  final LocationWeather weather;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    final l10n = appL10n(context);

    final glyph = weatherGlyphL10n(l10n, weather.weatherCode);

    // Подзаголовок «ощущается · влажность» — из того, что есть.
    final nowParts = <String>[
      if (weather.feelsLike != null)
        l10n.weatherFeelsLike(weather.feelsLike!.round()),
      if (weather.humidity != null) l10n.weatherHumidity(weather.humidity!),
    ];

    final airTiles = _airTiles(l10n, weather);

    final marineTiles = _marineTiles(l10n, weather);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(glyph.icon, size: 24, color: palette.info),
            const SizedBox(width: AppSpace.xs),
            Text(
              '${weather.temperature.round()}° · ${glyph.label}',
              style:
                  theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        if (nowParts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            nowParts.join(' · '),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: palette.onSurfaceMuted),
          ),
        ],
        if (airTiles.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s),
          _StatGrid(tiles: airTiles),
        ],
        if (marineTiles.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            l10n.weatherSea,
            style: AppText.eyebrowMuted.copyWith(color: palette.onSurfaceMuted),
          ),
          const SizedBox(height: AppSpace.xs),
          _StatGrid(tiles: marineTiles),
        ],
        const SizedBox(height: 6),
        for (var i = 0; i < weather.daily.length; i++)
          WeatherForecastRow(
            day: weather.daily[i],
            isToday: i == 0,
          ),
        const SizedBox(height: AppSpace.xs),
        Text(
          l10n.weatherSource,
          style: AppText.label.copyWith(
            color: palette.onSurfaceMuted,
          ),
        ),
      ],
    );
  }

  /// Плитки «сейчас»: ветер, порывы, облачность, давление, УФ,
  /// осадки. Отсутствующие в ответе — тихо пропускаются.
  static List<_StatTile> _airTiles(
    AppLocalizations l10n,
    LocationWeather weather,
  ) {
    return [
      _StatTile(
        icon: LucideIcons.wind,
        label: l10n.weatherWind,
        // параметры gen-l10n — в алфавитном порядке (dir, speed)
        value: l10n.weatherWindValue(
          compassPointLabelL10n(l10n, weather.windDirection),
          weather.windSpeed.round(),
        ),
      ),
      if (weather.windGusts != null)
        _StatTile(
          icon: LucideIcons.windArrowDown,
          label: l10n.weatherGusts,
          value: l10n.weatherMs(weather.windGusts!.round()),
        ),
      if (weather.cloudCover != null)
        _StatTile(
          icon: LucideIcons.cloud,
          label: l10n.weatherCloudCover,
          value: '${weather.cloudCover}%',
        ),
      if (weather.pressureMsl != null)
        _StatTile(
          icon: LucideIcons.gauge,
          label: l10n.weatherPressure,
          value: l10n.weatherHpa(weather.pressureMsl!.round()),
        ),
      if (weather.uvIndex != null)
        _StatTile(
          icon: LucideIcons.sun,
          label: l10n.weatherUvIndex,
          value: '${formatDecimalRu(weather.uvIndex!)} · '
              '${uvIndexLabelL10n(l10n, weather.uvIndex!)}',
        ),
      if (weather.precipitation != null)
        _StatTile(
          icon: LucideIcons.umbrella,
          label: l10n.weatherPrecipitation,
          value: l10n.weatherMm(formatDecimalRu(weather.precipitation!)),
        ),
    ];
  }

  /// Плитки моря: волна (высота · откуда), период, зыбь,
  /// ветровая волна, температура воды.
  static List<_StatTile> _marineTiles(
    AppLocalizations l10n,
    LocationWeather weather,
  ) {
    return [
      if (weather.waveHeight != null)
        _StatTile(
          icon: LucideIcons.waves,
          label: l10n.weatherWave,
          value: l10n.weatherM(formatDecimalRu(weather.waveHeight!)) +
              (weather.waveDirection != null
                  ? ' · ${compassPointLabelL10n(l10n, weather.waveDirection!)}'
                  : ''),
        ),
      if (weather.wavePeriod != null)
        _StatTile(
          icon: LucideIcons.timer,
          label: l10n.weatherWavePeriod,
          value: l10n.weatherSec(formatDecimalRu(weather.wavePeriod!)),
        ),
      if (weather.swellWaveHeight != null)
        _StatTile(
          icon: LucideIcons.waves,
          label: l10n.weatherSwell,
          value: l10n.weatherM(formatDecimalRu(weather.swellWaveHeight!)) +
              (weather.swellWavePeriod != null
                  ? ' · ${l10n.weatherSec(formatDecimalRu(weather.swellWavePeriod!))}'
                  : '') +
              (weather.swellWaveDirection != null
                  ? ' · ${compassPointLabelL10n(l10n, weather.swellWaveDirection!)}'
                  : ''),
        ),
      // Нулевая ветровая волна — шум, показываем только заметную.
      if (weather.windWaveHeight != null && weather.windWaveHeight! > 0.05)
        _StatTile(
          icon: LucideIcons.wind,
          label: l10n.weatherWindWave,
          value: l10n.weatherM(formatDecimalRu(weather.windWaveHeight!)),
        ),
      if (weather.seaSurfaceTemperature != null)
        _StatTile(
          icon: LucideIcons.thermometerSun,
          label: l10n.weatherWater,
          value: '${formatDecimalRu(weather.seaSurfaceTemperature!)}°',
        ),
    ];
  }
}

/// Сетка плиток статистики: 2 колонки на телефоне, 3 — от 520 px
/// (tile-подобные плашки sand, как шкала температуры прогноза).
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.tiles});

  final List<_StatTile> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;

        final columns = constraints.maxWidth >= 520 ? 3 : 2;

        final tileWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles)
              SizedBox(width: tileWidth, child: tile),
          ],
        );
      },
    );
  }
}

/// Плитка «подпись + значение»: иконка, приглушённая подпись,
/// весомое значение. MergeSemantics — одна смысловая точка.
class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;

  final String label;

  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final palette = AppPalette.of(context);

    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: palette.sand,
          borderRadius:
              const BorderRadius.all(Radius.circular(AppRadius.tile)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 14, color: palette.info),
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    // onSurface@0.8, а не muted: 11 px на sand —
                    // мелкий текст, muted даёт всего 3.84:1.
                    style: AppText.label.copyWith(
                      color: palette.onSurface.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: palette.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
