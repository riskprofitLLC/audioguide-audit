// Юнит-тесты мелких файлов (COV-MISC): дефолтные реализации
// абстрактного LocationGateway, геттер цепочки погоды, локализация
// каталога регионов, value-семантика MapStyleOp и дефолт
// ensureHighlightSource координатора оверлеев.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/gps/models/user_position.dart';
import 'package:island_guide/features/gps/services/location_gateway.dart';
import 'package:island_guide/features/map/services/map_overlay_sync.dart';
import 'package:island_guide/features/weather/models/weather.dart';
import 'package:island_guide/features/weather/services/fallback_weather_gateway.dart';
import 'package:island_guide/features/weather/services/weather_gateway.dart';
import 'package:island_guide/l10n/app_localizations.dart';

/// Минимальная реализация шлюза: только обязательные члены —
/// дефолтные методы проверяем на ней.
class _MinimalGateway extends LocationGateway {
  @override
  Future<LocationPermissionStatus> checkPermission() async =>
      LocationPermissionStatus.granted;

  @override
  Future<LocationPermissionStatus> ensurePermission() async =>
      LocationPermissionStatus.granted;

  @override
  Stream<UserPosition> get positions => const Stream.empty();

  @override
  Future<LocateResult> currentPosition() async => const LocateUnavailable();
}

class _StubWeatherGateway implements WeatherGateway {
  @override
  Future<LocationWeather?> fetch(double latitude, double longitude) async =>
      null;
}

/// Редактор стиля без переопределения ensureHighlightSource —
/// проверяем дефолтную реализацию базового класса.
class _BareEditor extends MapOverlayEditor {
  @override
  Future<Set<String>> getLayerIds() async => {};

  @override
  Future<Set<String>> getSourceIds() async => {};

  @override
  Future<void> removeLayer(String layerId) async {}

  @override
  Future<void> removeSource(String sourceId) async {}
}

void main() {
  group('LocationGateway: дефолтные реализации', () {
    test('isLocationAccuracyReduced по умолчанию — null (платформа не различает)',
        () async {
      expect(await _MinimalGateway().isLocationAccuracyReduced(), isNull);
    });

    test('platformLastKnownPosition по умолчанию — null', () async {
      expect(await _MinimalGateway().platformLastKnownPosition(), isNull);
    });

    test('serviceStatusChanges по умолчанию — пустой поток', () async {
      await expectLater(
        _MinimalGateway().serviceStatusChanges,
        emitsDone,
      );
    });
  });

  group('LocateResult: конструкторы результатов', () {
    test('все варианты создаются и несут данные', () {
      const position = UserPosition(
        latitude: 36.5,
        longitude: 29.1,
        accuracy: 5,
      );

      expect(const LocatePosition(position).position, same(position));
      expect(const LocateTimeout(), isA<LocateResult>());
      expect(const LocatePermissionDenied(), isA<LocateResult>());
      expect(const LocateServiceOff(), isA<LocateResult>());
      expect(const LocateUnavailable(), isA<LocateResult>());
    });
  });

  group('FallbackWeatherGateway', () {
    test('gateways отдаёт неизменяемый список источников по порядку', () {
      final first = _StubWeatherGateway();
      final second = _StubWeatherGateway();
      final gateway = FallbackWeatherGateway([first, second]);

      expect(gateway.gateways, [same(first), same(second)]);
      expect(
        () => gateway.gateways.add(_StubWeatherGateway()),
        throwsUnsupportedError,
      );
    });
  });

  group('region_catalog: локализация', () {
    final l10n = lookupAppLocalizations(const Locale('ru'));

    test('regionNameL10n: все регионы каталога и фолбэк на id', () {
      expect(regionNameL10n(l10n, 'fethiye'), l10n.regionFethiye);
      expect(regionNameL10n(l10n, 'lykia'), l10n.regionLykia);
      expect(regionNameL10n(l10n, 'caria'), l10n.regionCaria);
      expect(regionNameL10n(l10n, 'pamphylia'), l10n.regionPamphylia);
      expect(regionNameL10n(l10n, 'kilikia'), l10n.regionKilikia);
      // Неизвестный id — фолбэк на первый регион каталога.
      expect(regionNameL10n(l10n, 'atlantis'), kRegions.first.id);
    });

    test('regionSeaL10n: море — ARB-строка для любого региона', () {
      expect(regionSeaL10n(l10n, 'fethiye'), l10n.seaMediterranean);
      expect(regionSeaL10n(l10n, 'kilikia'), l10n.seaMediterranean);
    });

    test('countryL10n: Турция, Россия, пусто и неизвестная страна', () {
      expect(countryL10n(l10n, 'Турция'), l10n.countryTurkey);
      expect(countryL10n(l10n, 'Россия'), l10n.countryRussia);
      expect(countryL10n(l10n, null), l10n.countryFallback);
      expect(countryL10n(l10n, ''), l10n.countryFallback);
      expect(countryL10n(l10n, 'Греция'), 'Греция');
    });
  });

  group('MapStyleOp', () {
    test('равенство и hashCode по виду и идентификатору', () {
      const a = MapStyleOp(MapStyleOpKind.removeLayer, 'poi-balls');
      const b = MapStyleOp(MapStyleOpKind.removeLayer, 'poi-balls');
      const c = MapStyleOp(MapStyleOpKind.removeSource, 'poi-balls');
      const d = MapStyleOp(MapStyleOpKind.removeLayer, 'poi-icons');

      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
      expect(a, isNot(equals(d)));
      expect(a, isNot(equals('poi-balls')));
    });

    test('toString содержит вид операции и идентификатор', () {
      expect(
        const MapStyleOp(MapStyleOpKind.removeSource, 'pois').toString(),
        'removeSource(pois)',
      );
    });
  });

  group('MapOverlaySync', () {
    test('дефолтный ensureHighlightSource базового редактора — false',
        () async {
      expect(await _BareEditor().ensureHighlightSource(), isFalse);
    });

    test('generation растёт только через nextGeneration', () {
      final sync = MapOverlaySync(_BareEditor());

      expect(sync.generation, 0);
      expect(sync.nextGeneration(), 1);
      expect(sync.generation, 1);
      expect(sync.isStale(0), isTrue);
      expect(sync.isStale(1), isFalse);
    });
  });
}
