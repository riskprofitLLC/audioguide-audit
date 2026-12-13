// Глобальный слушатель ошибок плеера: событие errorStream → снекбар
// «Не удалось воспроизвести» с действиями «Повторить»/«Пропустить»
// через root-навигатор; без root-контекста — без краша (postFrame retry).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:island_guide/app/router.dart';
import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/audio/providers/audio_error_watcher.dart';
import 'package:island_guide/features/audio/providers/audio_player_provider.dart';
import 'package:island_guide/features/audio/services/audio_player_service.dart';
import 'package:island_guide/features/content/providers/content_providers.dart';
import 'package:island_guide/l10n/app_localizations.dart';
import 'package:island_guide/l10n/l10n.dart';
import 'package:island_guide/features/settings/providers/locale_provider.dart';

import 'fakes/fake_audio_gateway.dart';
import 'support/test_database.dart';

/// Минимальный хост вместо всего IslandGuideApp: роутер (нужен
/// rootNavigatorContext для снекбара) + локализация, без темы,
/// мини-плеера и прочих наблюдателей.
class _MinimalHost extends ConsumerStatefulWidget {
  const _MinimalHost();

  @override
  ConsumerState<_MinimalHost> createState() => _MinimalHostState();
}

class _MinimalHostState extends ConsumerState<_MinimalHost> {
  @override
  void initState() {
    super.initState();
    // Как в IslandGuideApp: подписка на ошибки плеера живёт всю сессию.
    ref.read(audioErrorWatcherProvider);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      theme: AppTheme.light,
      locale: const Locale('ru'),
      supportedLocales: kSupportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: AppRouter.router,
    );
  }
}

void main() {
  initTestDatabase();

  testWidgets('ошибка плеера показывает снекбар с «Повторить» и «Пропустить»',
      (tester) async {
    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(gateway: gateway);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(service),
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        ],
        child: const _MinimalHost(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump();

    // триггерим ошибку очереди: второе предложение не грузится после completed первого
    await service.playSentences(['a.mp3', 'b.mp3'], 'track.mp3');
    gateway.failSetAssetOnce = true;
    gateway.emitCompleted();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final l10n = appL10n(tester.element(find.byType(MaterialApp)));
    expect(find.text(l10n.playError), findsOneWidget);
    expect(find.text(l10n.retry), findsOneWidget);
    expect(find.text(l10n.skipSentence), findsOneWidget);
  });

  testWidgets('снекбар закрывается действием «Пропустить» без краша',
      (tester) async {
    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(gateway: gateway);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(service),
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        ],
        child: const _MinimalHost(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump();

    await service.playSentences(['a.mp3', 'b.mp3'], 'track.mp3');
    gateway.failSetAssetOnce = true;
    gateway.emitCompleted();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final l10n = appL10n(tester.element(find.byType(MaterialApp)));
    await tester.tap(find.text(l10n.skipSentence));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(l10n.playError), findsNothing);
  });

  testWidgets('«Повторить» в снекбаре зовёт retryCurrentSentence без краша',
      (tester) async {
    final gateway = FakeAudioGateway();
    final service = AudioPlayerService(gateway: gateway);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(service),
          currentIslandIdProvider.overrideWith((_) => 'gemiler'),
        ],
        child: const _MinimalHost(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump();

    await service.playSentences(['a.mp3', 'b.mp3'], 'track.mp3');
    gateway.failSetAssetOnce = true;
    gateway.emitCompleted();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final l10n = appL10n(tester.element(find.byType(MaterialApp)));
    await tester.tap(find.text(l10n.retry));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Снекбар закрыт действием, приложение живо.
    expect(find.text(l10n.playError), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
