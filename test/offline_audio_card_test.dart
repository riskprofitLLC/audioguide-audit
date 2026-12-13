// Карточка «Офлайн-аудио» в настройках (TASK E1): рендер, проверка кеша
// по тапу (без сети — poisFamily подменён пустым списком).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:typed_data';

import 'package:island_guide/features/audio/services/pack_audio_fetcher.dart';
import 'package:island_guide/features/content/models/region_catalog.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/features/settings/presentation/widgets/offline_audio_card.dart';


class _FakeFetcher implements PackAudioFetcher {
  final Set<String> cached = {};

  @override
  Future<Uint8List?> ensureCached(String url) async {
    cached.add(url);
    return Uint8List(4);
  }

  @override
  Future<bool> isCached(String url) async => cached.contains(url);

  @override
  Future<Uint8List?> readCached(String url) async =>
      cached.contains(url) ? Uint8List(4) : null;

  @override
  Future<int> purgeLocaleAudio(String packLocale) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _poi = Poi(
  id: 'poi-01',
  title: 'Точка',
  latitude: 36.0,
  longitude: 29.0,
  audioPath: 'no-way/poi-01.mp3',
  audioSentences: 2,
);


void main() {
  testWidgets('карточка показывает заголовок и кнопки', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: OfflineAudioCard())),
        ),
      ),
    );

    expect(find.text('Офлайн-аудио'), findsOneWidget);
    expect(find.text('Скачать всё'), findsOneWidget);
    expect(find.text('Проверить кеш'), findsOneWidget);
  });

  testWidgets('«Проверить кеш» показывает «В кеше: 0 из 0» при пустом каталоге',
      (tester) async {
    final overrides = [
      for (final loc in kLocationIds)
        poisFamily(loc).overrideWith((ref) async => <Poi>[]),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: OfflineAudioCard())),
        ),
      ),
    );

    await tester.tap(find.text('Проверить кеш'));
    await tester.pumpAndSettle();

    expect(find.text('В кеше: 0 из 0 файлов'), findsOneWidget);
  });

  testWidgets('«Скачать всё» скачивает файлы и показывает итог',
      (tester) async {
    final fetcher = _FakeFetcher();
    final overrides = [
      for (final loc in kLocationIds)
        poisFamily(loc).overrideWith((ref) async => [_poi]),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OfflineAudioCard(fetcher: fetcher),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Скачать всё'));
    await tester.pumpAndSettle();

    // 12 локаций × 2 предложения = 24 файла скачано.
    expect(fetcher.cached.length, kLocationIds.length * 2);
    expect(find.textContaining('Готово'), findsOneWidget);
  });
}
