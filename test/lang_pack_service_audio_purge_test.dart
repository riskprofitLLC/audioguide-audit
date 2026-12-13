// N8: хук onPackAudioInvalidated в LangPackService — вызывается при
// invalidatePack, deletePack и при коммите новой версии пака в
// downloadPack (замена версии), но НЕ когда пак уже свежий (тот же digest).

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/content/models/lang_pack.dart';
import 'package:island_guide/features/content/services/lang_pack_service.dart';
import 'package:island_guide/features/content/services/lang_pack_storage.dart';


class _FakeHttp implements LangPackHttpClient {
  _FakeHttp(this.routes);

  final Map<String, Uint8List> routes;

  @override
  Future<Uint8List> get(Uri url) async {
    final bytes = routes[url.toString()];
    if (bytes == null) throw Exception('offline: $url');
    return bytes;
  }
}


class _FakeStorage implements LangPackStorage {
  final Map<String, Uint8List> files = {};

  @override
  Future<Uint8List?> read(String locale, String relPath) async =>
      files['$locale/$relPath'];

  @override
  Future<void> write(String locale, String relPath, Uint8List bytes) async {
    files['$locale/$relPath'] = bytes;
  }

  @override
  Future<void> clear(String locale) async {
    files.removeWhere((k, _) => k.startsWith('$locale/'));
  }
}


LangPackManifest _manifest(String digest, String file, String content) {
  final blob = utf8.encode(content);
  return LangPackManifest.fromJson({
    'format': 1,
    'locale': 'en-US',
    'digest': digest,
    'audioBase': '/audioguide/audio-store',
    'meta': const {'regions': {}, 'locations': {}, 'trails': {}},
    'locations': {
      'gemiler': {
        'file': file,
        'sha256': sha256.convert(blob).toString(),
        'pois': 1,
        'sentences': 1,
        'audioFiles': 0,
      },
    },
  });
}


extension on LangPackManifest {
  Map<String, dynamic> toJsonForTest() => {
        'format': format,
        'locale': locale,
        'digest': digest,
        'meta': {'regions': {}, 'locations': {}, 'trails': {}},
        'locations': {
          for (final e in locations.entries)
            e.key: {
              'file': e.value.file,
              'sha256': e.value.sha256,
              'pois': e.value.pois,
              'sentences': e.value.sentences,
              'audioFiles': e.value.audioFiles,
            },
        },
      };
}


LangPackService _service({
  required LangPackHttpClient http,
  required LangPackStorage storage,
  required Map<String, String> settings,
  void Function(String)? onPurge,
}) {
  final service = LangPackService(
    httpClient: http,
    storage: storage,
    baseUrl: 'https://packs.test',
    readSetting: (k) => settings[k],
    writeSetting: (k, v) => settings[k] = v,
    removeSetting: settings.remove,
  );
  service.onPackAudioInvalidated = onPurge;
  return service;
}


void main() {
  test('invalidatePack зовёт purge аудио локали', () {
    final settings = <String, String>{LangPackService.indexKey: '{"en-US":"d1"}'};
    final purged = <String>[];
    final service = _service(
      http: _FakeHttp({}),
      storage: _FakeStorage(),
      settings: settings,
      onPurge: purged.add,
    );

    service.invalidatePack('en-US');

    expect(purged, ['en-US']);
    expect(service.isDownloaded('en-US'), isFalse);
  });

  test('invalidatePack зовёт purge аудио локали', () async {
    final settings = <String, String>{LangPackService.indexKey: '{"en-US":"d1"}'};
    final purged = <String>[];
    final service = _service(
      http: _FakeHttp({}),
      storage: _FakeStorage(),
      settings: settings,
      onPurge: purged.add,
    );

    service.invalidatePack('en-US');
    await pumpEventQueue();

    expect(purged, ['en-US']);
  });

  test('downloadPack с новой версией пака зовёт purge после коммита', () async {
    final settings = <String, String>{};
    final purged = <String>[];
    const file = 'fethiye/gemiler/poi.json';
    const content = '[{"id":"poi-01"}]';
    final manifest = _manifest('digest-v2', file, content);
    final manifestBytes = utf8.encode(jsonEncode(manifest.toJsonForTest()));
    final http = _FakeHttp({
      'https://packs.test/packs/en-US/manifest.json': manifestBytes,
      'https://packs.test/packs/en-US/$file': utf8.encode(content),
    });
    final service = _service(
      http: http,
      storage: _FakeStorage(),
      settings: settings,
      onPurge: purged.add,
    );

    await service.downloadPack('en-US');

    expect(purged, ['en-US'], reason: 'новая версия пака заменила старую — аудио чистим');
    expect(service.isDownloaded('en-US'), isTrue);
  });

  test('downloadPack с ТЕМ ЖЕ digest (пак уже свежий) purge НЕ зовёт', () async {
    final settings = <String, String>{};
    final purged = <String>[];
    const file = 'fethiye/gemiler/poi.json';
    const content = '[{"id":"poi-01"}]';
    final manifest = _manifest('digest-v1', file, content);
    final manifestBytes = utf8.encode(jsonEncode(manifest.toJsonForTest()));
    final http = _FakeHttp({
      'https://packs.test/packs/en-US/manifest.json': manifestBytes,
      'https://packs.test/packs/en-US/$file': utf8.encode(content),
    });
    final storage = _FakeStorage();
    final service = _service(
      http: http,
      storage: storage,
      settings: settings,
      onPurge: purged.add,
    );
    // Первая скачка — коммит + purge (замена с «ничего»).
    await service.downloadPack('en-US');
    expect(purged, ['en-US']);
    // Вторая скачка той же версии — из кеша, без purge.
    await service.downloadPack('en-US');
    expect(purged, ['en-US'], reason: 'та же версия — аудио не трогаем');
  });

  test('хук, бросающий исключение, не роняет invalidatePack', () {
    final settings = <String, String>{LangPackService.indexKey: '{"en-US":"d1"}'};
    final service = _service(
      http: _FakeHttp({}),
      storage: _FakeStorage(),
      settings: settings,
      onPurge: (_) => throw StateError('кеш аудио недоступен'),
    );

    service.invalidatePack('en-US'); // не должно бросать

    expect(service.isDownloaded('en-US'), isFalse);
  });
}
