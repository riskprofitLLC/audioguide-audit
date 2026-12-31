import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets.dart';
import '../../../../l10n/l10n.dart';
import '../../../../features/map/presentation/widgets/weather_sheet.dart';
import '../../../../features/weather/providers/weather_providers.dart';

/// Тело шторки «Погода в этом месте»: запрос по координатам
/// самой точки. Первый показ берёт кеш (TTL 30 минут), кнопка
/// «Обновить» принудительно перезапрашивает API.
class PoiWeatherSheetBody extends ConsumerStatefulWidget {
  const PoiWeatherSheetBody({
    super.key,
    required this.latitude,
    required this.longitude,
  });

  final double latitude;

  final double longitude;

  @override
  ConsumerState<PoiWeatherSheetBody> createState() =>
      PoiWeatherSheetBodyState();
}

class PoiWeatherSheetBodyState extends ConsumerState<PoiWeatherSheetBody> {
  /// Счётчик обновлений: рост создаёт новый инстанс
  /// [poiWeatherProvider] — перезапрос мимо кеша.
  int _refreshGen = 0;

  @override
  Widget build(BuildContext context) {
    final point = (
      lat: widget.latitude,
      lng: widget.longitude,
      gen: _refreshGen,
    );

    final weatherAsync = ref.watch(poiWeatherProvider(point));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        weatherAsync.when(
          loading: () => Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: AppSpace.s),
                Text(appL10n(context).weatherLoading),
              ],
            ),
          ),
          error: (error, _) => _unavailable(context),
          data: (weather) => weather == null
              ? _unavailable(context)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WeatherSheet(weather: weather),
                  ],
                ),
        ),
        const SizedBox(height: AppSpace.s),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _refreshGen++),
            icon: const Icon(LucideIcons.refreshCw, size: 16),
            label: Text(appL10n(context).refresh),
          ),
        ),
      ],
    );
  }

  /// Нет сети или API не ответил: погода — онлайн-обогащение.
  Widget _unavailable(BuildContext context) {
    return StatePlaceholder(
      compact: true,
      icon: LucideIcons.cloudOff,
      title: appL10n(context).weatherUnavailable,
      description: appL10n(context).weatherUnavailableDesc,
    );
  }
}
