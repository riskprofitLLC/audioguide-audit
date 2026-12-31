import '../models/weather.dart';
import 'weather_gateway.dart';

/// Шлюз-цепочка: пробует источники по порядку и возвращает
/// первый непустой ответ. Open-Meteo в России работает
/// нестабильно, поэтому за ним стоят резервные бесплатные
/// источники без ключа (wttr.in, met.no).
///
/// Все источники недоступны — `null`, как и раньше: погода —
/// онлайн-обогащение, офлайн-ядро не страдает.
class FallbackWeatherGateway implements WeatherGateway {
  FallbackWeatherGateway(this._gateways);

  final List<WeatherGateway> _gateways;

  /// Порядок источников (для тестов/диагностики).
  List<WeatherGateway> get gateways => List.unmodifiable(_gateways);

  /// Общий потолок на всю цепочку: без него три источника с
  /// таймаутами по ~7 с каждый давали бы до ~20 с ожидания.
  static const _chainTimeout = Duration(seconds: 12);

  @override
  Future<LocationWeather?> fetch(double latitude, double longitude) {
    return _fetchChain(latitude, longitude).timeout(
      _chainTimeout,
      onTimeout: () => null,
    );
  }

  Future<LocationWeather?> _fetchChain(double latitude, double longitude) async {
    for (final gateway in _gateways) {
      final weather = await gateway.fetch(latitude, longitude);

      if (weather != null) {
        return weather;
      }
    }

    return null;
  }
}
