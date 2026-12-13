// playPoiAudio: точка без аудио — ранний выход; ошибка playTrack
// (автоплей-блокировка web) ловится и только логируется, наружу не идёт.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/audio/providers/audio_player_provider.dart';
import 'package:island_guide/features/audio/providers/auto_audio_provider.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';
import 'package:island_guide/features/poi/models/poi.dart';
import 'package:island_guide/l10n/app_localizations.dart';

import 'fakes/fake_audio_gateway.dart';

Poi _poi({String? audio}) => Poi(
  id: 'poi-01',
  title: 'Точка',
  latitude: 36.6,
  longitude: 29.1,
  audioPath: audio,
);

class _Runner extends ConsumerStatefulWidget {
  const _Runner({required this.poi});
  final Poi poi;

  @override
  ConsumerState<_Runner> createState() => _RunnerState();
}

class _RunnerState extends ConsumerState<_Runner> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      playPoiAudio(ref, poi: widget.poi, islandId: 'gemiler');
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox());
}

Future<FakeAudioGateway> _run(WidgetTester tester, {required Poi poi, bool failPlay = false}) async {
  final gateway = FakeAudioGateway()..failPlay = failPlay;
  final service = AudioPlayerService(gateway: gateway);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [audioPlayerServiceProvider.overrideWithValue(service)],
      child: MaterialApp(locale: const Locale('ru'), localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: _Runner(poi: poi)),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
  return gateway;
}

void main() {
  testWidgets('poi без аудио — playTrack не вызывается, исключения нет', (tester) async {
    final gateway = await _run(tester, poi: _poi());
    expect(gateway.playCalls, 0);
  });

  testWidgets('ошибка старта (failPlay) ловится, без исключения наружу', (tester) async {
    final gateway = await _run(
      tester,
      poi: _poi(audio: 'audio/no-way/poi-01.mp3'),
      failPlay: true,
    );
    expect(find.byType(Scaffold), findsOneWidget);
    // Попытка воспроизведения была — ошибка поймана внутри, а не
    // «молча ничего не сделали».
    expect(gateway.playCalls, 1);
  });

  testWidgets('успешный старт — трек загружен и играет', (tester) async {
    final gateway = await _run(tester, poi: _poi(audio: 'audio/no-way/poi-01.mp3'));
    expect(gateway.loaded, isNotEmpty);
    expect(gateway.loaded.single, contains('poi-01'));
    expect(gateway.playCalls, 1);
  });
}
