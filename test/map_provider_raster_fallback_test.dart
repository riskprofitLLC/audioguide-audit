// regionMapStyleFamily: регион БЕЗ векторной карты (manifest.map пуст,
// например kilikia) → растровый OSM-фолбэк; регион с картой → pmtiles-стиль.
// Сервисы карты подменены фейками, ассеты не читаются.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/manifest.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/map/providers/map_provider.dart';

Manifest _manifest(String id, String map) => Manifest(
  id: id,
  name: id,
  country: 'TR',
  version: 1,
  language: 'ru',
  map: map,
  trails: 'trails.geojson',
  poi: 'poi.json',
  audio: 'audio',
  images: 'images',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // pmtilesUrl на io раскладывает ассет через path_provider
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => '/tmp/island_guide_test_support',
  );

  test('регион без карты → растровый фолбэк-стиль', () async {
    final container = ProviderContainer(
      overrides: [
        regionManifestFamily('kilikia').overrideWith((_) async => _manifest('kilikia', '')),
      ],
    );
    addTearDown(container.dispose);

    final style = await container.read(regionMapStyleFamily('kilikia').future);
    expect(style, isNotNull);
    expect(style, contains('raster'), reason: 'в стиле растровый источник OSM');
    expect(style, isNot(contains('pmtiles://')));
  });

  test('регион с картой → pmtiles-источник в стиле', () async {
    final container = ProviderContainer(
      overrides: [
        regionManifestFamily('fethiye').overrideWith((_) async => _manifest('fethiye', 'map.pmtiles')),
      ],
    );
    addTearDown(container.dispose);

    final style = await container.read(regionMapStyleFamily('fethiye').future);
    expect(style, contains('pmtiles://'));
    expect(style, contains('fethiye'));
  });
}
