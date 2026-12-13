// met.no / wttr.in отдают часть чисел СТРОКАМИ — парсеры обязаны
// приводить их (_d/_i ветки value is String). Гоняем через полный fetch
// с фейковым http-клиентом.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:island_guide/features/weather/services/met_no_weather_gateway.dart';
import 'package:island_guide/features/weather/services/wttr_weather_gateway.dart';

http.Client _jsonClient(Object body, {int status = 200}) => MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      ),
    );

void main() {
  group('MetNoWeatherGateway — строковые числа', () {
    test('air_temperature/relative_humidity строками парсятся', () async {
      final gw = MetNoWeatherGateway(client: _jsonClient({
        'properties': {
          'timeseries': [
            {
              'time': '2026-11-29T12:00:00Z',
              'data': {
                'instant': {
                  'details': {
                    'air_temperature': '12.5',
                    'relative_humidity': '67',
                    'wind_speed': '3.1',
                    'wind_from_direction': '180',
                    'air_pressure_at_sea_level': '1013.2',
                  },
                },
                'next_1_hours': {
                  'summary': {'symbol_code': 'partlycloudy'},
                  'details': {'precipitation_amount': '0.0'},
                },
              },
            },
          ],
        },
      }));
      final w = await gw.fetch(36.6, 29.1);
      expect(w, isNotNull);
      expect(w!.temperature, 12.5);
      expect(w.humidity, 67);
      expect(w.windSpeed, 3.1);
      expect(w.weatherCode, 2);
    });

    test('не-200 → null', () async {
      final gw = MetNoWeatherGateway(client: _jsonClient({}, status: 403));
      expect(await gw.fetch(36.6, 29.1), isNull);
    });

    test('пустой timeseries → null', () async {
      final gw = MetNoWeatherGateway(client: _jsonClient({
        'properties': {'timeseries': []},
      }));
      expect(await gw.fetch(36.6, 29.1), isNull);
    });
  });

  group('WttrWeatherGateway — строковые числа', () {
    test('current_condition со строковыми числами парсится', () async {
      final gw = WttrInWeatherGateway(client: _jsonClient({
        'current_condition': [
          {
            'temp_C': '15',
            'FeelsLikeC': '14',
            'humidity': '60',
            'weatherCode': '116',
            'windspeedKmph': '12',
            'winddir16Point': 'S',
            'weatherDesc': [{'value': 'Partly cloudy'}],
          },
        ],
        'weather': [
          {
            'date': '2026-11-29',
            'maxtempC': '18',
            'mintempC': '9',
            'hourly': [],
          },
        ],
      }));
      final w = await gw.fetch(36.6, 29.1);
      expect(w, isNotNull);
      expect(w!.temperature, 15);
      expect(w.humidity, 60);
    });

    test('пустой ответ → null', () async {
      final gw = WttrInWeatherGateway(client: _jsonClient({'current_condition': []}));
      expect(await gw.fetch(36.6, 29.1), isNull);
    });
  });
}
