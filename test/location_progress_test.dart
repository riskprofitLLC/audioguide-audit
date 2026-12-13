// Виджет-тесты полосы прогресса локации (B2.2, 8-й проход):
// «Прослушано N из M» + заполнение. Считаются только точки
// С АУДИО, при нуле прослушанных полоса не показывается вовсе.
//
// Провайдеры подменяются override'ами — контент не сием.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/features/home/presentation/widgets/location_progress.dart';
import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/features/settings/providers/listened_providers.dart';

/// Notifier-провайдер слушает настройки; в тесте состояние
/// подаётся напрямую через overrideWithValue.
class _Listened extends ListenedNotifier {
  _Listened(this._initial);

  final Set<String> _initial;

  @override
  Set<String> build() => _initial;
}

Poi _poi(String id, {bool audio = true}) {
  return Poi(
    id: id,
    title: 'Точка $id',
    latitude: 36.2,
    longitude: 29.9,
    audioPath: audio ? 'content/x/audio/no-way/$id.mp3' : null,
    audioMs: audio ? 60000 : null,
  );
}

Widget _host({
  required List<Poi> pois,
  required Set<String> listened,
  required String islandId,
}) {
  return ProviderScope(
    overrides: [
      poisFamily(islandId).overrideWith((ref) async => pois),
      // Notifier-провайдер: подставляем состояние напрямую, без
      // чтения настроек.
      listenedSetProvider.overrideWith(() => _Listened(listened)),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: LocationProgressBar(islandId: islandId)),
    ),
  );
}

void main() {
  testWidgets('нет точек — полосы нет', (tester) async {
    await tester.pumpWidget(
      _host(pois: const [], listened: const {}, islandId: 'gemiler'),
    );

    expect(find.byKey(const ValueKey('location-progress')), findsNothing);
  });

  testWidgets('нет точек с аудио — полосы нет', (tester) async {
    await tester.pumpWidget(
      _host(
        pois: [_poi('poi-01', audio: false)],
        listened: const {},
        islandId: 'gemiler',
      ),
    );

    expect(find.byKey(const ValueKey('location-progress')), findsNothing);
  });

  testWidgets('ничего не прослушано — тишина вместо нулей', (tester) async {
    await tester.pumpWidget(
      _host(
        pois: [_poi('poi-01'), _poi('poi-02')],
        listened: const {},
        islandId: 'gemiler',
      ),
    );

    expect(find.byKey(const ValueKey('location-progress')), findsNothing);
    expect(find.textContaining('Прослушано'), findsNothing);
  });

  testWidgets('считает только точки с аудио и свой набор прослушанных',
      (tester) async {
    await tester.pumpWidget(
      _host(
        pois: [
          _poi('poi-01'),
          _poi('poi-02'),
          _poi('poi-03'),
          // Без аудио в знаменатель не идёт.
          _poi('poi-04', audio: false),
        ],
        // Ключ чужой локации не считается.
        listened: const {'gemiler/poi-01', 'kekova/poi-09'},
        islandId: 'gemiler',
      ),
    );

    await tester.pumpAndSettle();

    // Две из трёх «озвученных»: poi-04 без аудио в знаменатель не
    // идёт, чужой ключ локации не считается.
    expect(find.text('Прослушано 1 из 3'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('другая локация не пересекается по ключам', (tester) async {
    await tester.pumpWidget(
      _host(
        pois: [_poi('poi-01'), _poi('poi-02')],
        listened: const {'kekova/poi-01'},
        islandId: 'kekova',
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Прослушано 1 из 2'), findsOneWidget);
  });
}
