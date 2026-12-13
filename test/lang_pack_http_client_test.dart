// N-F14: ветка реального HTTP-клиента пака (HttpLangPackClient) —
// getWithMeta с content-length ответа (байтовый прогресс M2) и
// get с no-cache — раньше покрывались только фейковым клиентом.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:island_guide/features/content/services/lang_pack_service.dart';

/// Клиент, отдающий chunked-ответ без заголовка content-length.
class _ChunkedClient extends http.BaseClient {
  _ChunkedClient(this.bytes);

  final Uint8List bytes;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(Stream.value(bytes), 200);
  }
}

void main() {
  group('HttpLangPackClient', () {
    test('get: 200 → байты, заголовок Cache-Control: no-cache', () async {
      http.Request? seen;
      final client = MockClient((request) async {
        seen = request;
        return http.Response.bytes(Uint8List.fromList([1, 2, 3]), 200);
      });

      final bytes = await HttpLangPackClient(client: client)
          .get(Uri.parse('https://h.test/packs/en-US/manifest.json'));

      expect(bytes, [1, 2, 3]);
      expect(seen?.headers['cache-control'], 'no-cache');
    });

    test('get: не-200 → исключение с кодом', () async {
      final client = MockClient(
        (_) async => http.Response('nope', 404),
      );

      expect(
        () => HttpLangPackClient(client: client)
            .get(Uri.parse('https://h.test/x')),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('404'),
        )),
      );
    });

    test('getWithMeta: 200 с Content-Length → байты + contentLength (байтовый прогресс M2)',
        () async {
      final client = MockClient((request) async {
        expect(request.headers['cache-control'], 'no-cache');
        return http.Response.bytes(
          Uint8List.fromList(List.filled(100, 7)),
          200,
          headers: {'content-length': '100'},
        );
      });

      final meta = await HttpLangPackClient(client: client)
          .getWithMeta(Uri.parse('https://h.test/packs/en-US/fethiye/gemiler/poi.json'));

      expect(meta.bytes.length, 100);
      expect(meta.contentLength, 100);
    });

    test('getWithMeta: chunked-ответ без Content-Length → contentLength подставлен из байтов (фолбэк на длину)',
        () async {
      // StreamedResponse без заголовка content-length: http.Client.get()
      // собирает Response из потока и подставляет длину тела — у реального
      // клиента contentLength всегда заполнен.
      final client = _ChunkedClient(Uint8List.fromList([9, 9]));

      final meta = await HttpLangPackClient(client: client)
          .getWithMeta(Uri.parse('https://h.test/x'));

      expect(meta.bytes, [9, 9]);
      expect(meta.contentLength, 2);
    });

    test('getWithMeta: не-200 → исключение', () async {
      final client = MockClient((_) async => http.Response('err', 500));

      expect(
        () => HttpLangPackClient(client: client)
            .getWithMeta(Uri.parse('https://h.test/x')),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('500'),
        )),
      );
    });
  });
}
