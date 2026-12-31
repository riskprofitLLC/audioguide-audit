import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/l10n.dart';
import '../../../app/navigation/navigation_shell.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/services/app_initializer.dart';
import '../../../core/widgets/entrance.dart';
import '../../../features/content/models/region_catalog.dart';
import '../../../features/map/presentation/widgets/map_preview.dart';
import '../../../features/content/providers/content_providers.dart';
import '../../../features/favorites/providers/favorites_providers.dart';
import '../../../features/onboarding/onboarding.dart';
import '../../../features/poi/models/poi.dart';
import '../../../features/settings/providers/listened_providers.dart';
import '../../../features/trails/models/trail.dart';
import 'widgets/continue_card.dart';
import 'widgets/home_floating_header.dart';
import 'widgets/location_progress.dart';
import 'widgets/home_notices.dart';
import 'widgets/home_list_slivers.dart';
import '../../settings/presentation/widgets/language_pack_notice.dart';
import '../models/home_model.dart';


/// Главный экран: регион, локации, достопримечательности
/// и маршруты.
///
/// Регион со своей офлайн-картой выбирается каруселью
/// [RegionSwitcher]; внутри региона карусель [LocationSwitcher]
/// переключает локации (острова и прибрежные зоны). Контент
/// локации грузится из её офлайн-пакета через провайдеры
/// `content_providers.dart`.
///
/// Списки — ленивые slivers (B15): на широком экране (≥1000 px)
/// страница двухколоночная (B4) — слева шапка региона, чипы и
/// карта, справа маршруты и места; на узком — одна колонка в
/// прежнем порядке.
///
/// Секции появляются каскадом ([Entrance]) — один раз за сессию.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  /// Счётчик пересчётов группировки главной — только для тестов
  /// (паттерн ContentTile.debugCreatedCount): тап по звезде не
  /// должен пересчитывать модель (A7, 10-й проход).
  static int debugModelComputations = 0;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

/// Каскад появления секций уже играл в этой сессии.
///
/// Глобальный ValueNotifier, а не Riverpod-провайдер: флаг
/// переживает dispose страницы (ref в dispose недоступен при
/// финализации дерева), а нужен ровно один раз за сессию —
/// при первом уходе с главной.
final homeEntrancePlayed = ValueNotifier<bool>(false);

class _HomePageState extends ConsumerState<HomePage> {
  @override
  void initState() {
    super.initState();

    // Онбординг первого запуска (B8): один раз, постфреймом —
    // поверх уже собранной главной. Провайдер включается только
    // в main.dart (тесты без оверрайда диалога не увидят).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (ref.read(showOnboardingProvider)) {
        showFirstLaunchOnboarding(context);
      }
    });
  }

  @override
  void dispose() {
    // Первый уход с главной — каскад в этой сессии уже сыгран.
    homeEntrancePlayed.value = true;
    super.dispose();
  }

  // A7 (10-й проход): мемо-кеш группировки главной. Тяжёлая
  // часть (сортировка POI, разбивка по маршрутам) пересчитывается
  // ТОЛЬКО при смене списков точек/маршрутов; тап по звезде
  // меняет лишь избранное и переиспользует готовую модель.
  HomeModel? _homeModelCache;

  List<Poi>? _homeModelPois;

  List<Trail>? _homeModelTrails;

  HomeModel _homeModel(List<Poi> pois, List<Trail> trails) {
    final cached = _homeModelCache;

    if (cached != null &&
        identical(_homeModelPois, pois) &&
        identical(_homeModelTrails, trails)) {
      return cached;
    }

    // Группировка — чистая функция buildHomeModel (D5/R3).
    final model = buildHomeModel(pois, trails);

    _homeModelCache = model;

    _homeModelPois = pois;

    _homeModelTrails = trails;

    HomePage.debugModelComputations++;

    return model;
  }

  @override
  Widget build(BuildContext context) {
    final entrancePlayed = homeEntrancePlayed.value;

    final currentIslandId = ref.watch(currentIslandIdProvider);

    final manifestAsync = ref.watch(islandContentProvider);

    final poisAsync = ref.watch(poisProvider);

    final trailsAsync = ref.watch(trailsProvider);

    final favorites = ref.watch(favoritesControllerProvider);

    // Подписка на «прослушано» — на уровне build (A10, 9-й
    // проход): раньше watch жил в itemBuilder и дублировался на
    // каждую запись.
    final listened = ref.watch(listenedSetProvider);

    final islandId = manifestAsync.value?.id ?? currentIslandId;
    final regionAsync = ref.watch(regionContentProvider);
    // Локация вне каталога не роняет build: regionOfLocation бросает
    // StateError('Bad state: No element') — AU-X5. Фолбэк — текущий
    // регион контекста (его провайдер сам безопасен к неизвестному id).
    final fallbackRegion = ref.watch(currentRegionProvider);
    final region = regionOfLocationOrNull(islandId) ?? fallbackRegion;
    final regionSea = regionSeaL10n(appL10n(context), region.id);
    final isStub = manifestAsync.value?.stub ?? false;

    // Б15 (находка 19-го прохода): при смене локации через карту
    // манифест нового острова готов мгновенно (кеш), а
    // обёртки poisProvider/trailsProvider ещё «едут» и держат
    // previous-список СТАРОЙ локации (Riverpod:
    // copyWithPrevious). Один кадр строил тайлы «остров новый +
    // данные прежние»: битые пути фото (404), hero-теги и
    // ссылки. Списки принимаются только в состоянии AsyncData —
    // микс исключён, оверрайды тестов сохраняются.
    final pois = switch (poisAsync) {
      final AsyncData<List<Poi>> data => data.value,
      _ => const <Poi>[],
    };

    final trails = switch (trailsAsync) {
      final AsyncData<List<Trail>> data => data.value,
      _ => const <Trail>[],
    };

    // A7 (10-й проход): тяжёлая группировка (сортировка POI,
    // разбивка по маршрутам) мемоизируется по идентичности
    // списков — тап по звезде меняет только избранное и НЕ
    // пересчитывает группировку всех точек локации.
    final model = _homeModel(pois, trails);

    final islandFilterOn = ref.watch(islandStarFilterProvider).contains(islandId);
    final hikingForbidden = manifestAsync.value?.hikingForbidden == true;
    final initError = ref.watch(initErrorProvider);

    // Секция «Маршруты» будет показана — звёздочка-фильтр живёт
    // только в ней (B3); если маршрутов нет, фильтр переезжает в
    // первую доступную секцию («Вне маршрута»).
    final hasTrailSection = trailsAsync.hasValue && trails.isNotEmpty;

    // Глобальный SafeArea убран (edge-to-edge hero в деталях):
    // верхний отступ отсчитываем от статус-бара сами.
    final topInset = MediaQuery.paddingOf(context).top;

    // Двухколоночность меряется по ДОСТУПНОЙ ширине внутри
    // шелла (LayoutBuilder), а не по окну: на десктопе рельс
    // отъедает до 256 px, и при окне ~1000 px спискам
    // оставалось ~320 px (P0-1, 5-й проход).
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;

        final wide = available >= 1000;

        final extraWide = available >= 1400;
        final leftColumnWidth =
            (available * 0.44).clamp(360.0, extraWide ? 560.0 : 500.0);

        // Карта-герой на узком экране: заметно выше прежней и
        // уходит под верхнюю кромку, шапка парит поверх неё.
        final narrowMapHeight =
            (constraints.maxHeight * 0.55).clamp(380.0, 560.0);

        final eyebrowText =
            '${regionSea.toUpperCase()} · ${countryL10n(appL10n(context), regionAsync.value?.country).toUpperCase()}';

        final header = HomeFloatingHeader(
          entrancePlayed: entrancePlayed,
          eyebrowText: eyebrowText,
          showEyebrow: !isStub,
        );

        final notices = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (initError != null) ...[
              InitErrorNotice(
                error: initError,
                onRetry: () {
                  unawaited(() async {
                    final error = await AppInitializer.retry();
                    if (!context.mounted) return;
                    ref.read(initErrorProvider.notifier).state = error;
                  }());
                },
              ),
              const SizedBox(height: AppSpace.m),
            ],
            const LanguagePackNotice(),
            if (!kIsWeb)
              Text(
                appL10n(context).offlineStatusNative,
                style: AppText.label.copyWith(
                  letterSpacing: 0.4,
                  color: AppPalette.of(context).onSurfaceMuted,
                ),
              ),
          ],
        );

        final continueAndProgress = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ContinueCard(),
            LocationProgressBar(islandId: islandId),
          ],
        );

        // Широкий экран (≥1000 px): слева карта на всю высоту
        // колонки с плавающей шапкой, справа прокручиваемый список.
        if (wide) {
          return Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: leftColumnWidth,
                  child: Stack(
                    children: [
                      if (isStub)
                        Positioned.fill(
                          child: ColoredBox(
                            color: AppPalette.of(context).sandLight,
                          ),
                        )
                      else
                        Positioned.fill(
                          child: MapPreview(
                            onTap: () {
                              context.go('/map?island=$islandId');
                            },
                            islandId: islandId,
                            height: constraints.maxHeight,
                            frameless: true,
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(28),
                            ),
                            expandButtonBottom: 20,
                            attributionMargin: 16,
                            activePaths: const {'/', '/home'},
                          ),
                        ),
                      Positioned(
                        top: topInset + 16,
                        left: 16,
                        right: 16,
                        child: header,
                      ),
                    ],
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  color: AppPalette.of(context).sand,
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(AppSpace.m, AppSpace.m, AppSpace.m, 0),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (isStub) ...[
                                const InDevelopmentNotice(),
                                const SizedBox(height: AppSpace.m),
                              ],
                              notices,
                              if (!isStub) continueAndProgress,
                            ],
                          ),
                        ),
                      ),
                      ...buildHomeListSlivers(
                        context: context,
                        ref: ref,
                        model: model,
                        islandId: islandId,
                        favorites: favorites,
                        listened: listened,
                        entrancePlayed: entrancePlayed,
                        islandFilterOn: islandFilterOn,
                        hasTrailSection: hasTrailSection,
                        hikingForbidden: hikingForbidden,
                        trailsHasError: trailsAsync.hasError,
                        trailsIsLoading: trailsAsync.isLoading,
                        poisIsLoading: poisAsync.isLoading,
                        trailsCount: trails.length,
                        trailNotice: manifestAsync.value?.trailNotice,
                        isBoat: manifestAsync.value?.isBoat == true,
                        boatSpeedKmh:
                            manifestAsync.value?.effectiveBoatSpeedKmh ?? 8.0,
                      ),
                      SliverPadding(
                        padding: EdgeInsets.only(
                          bottom: NavigationShell.contentBottomInset(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // Узкий экран: карта-герой во всю ширину и до верхней
        // кромки, шапка поверх неё, ниже — ленивый список.
        return Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: isStub
                    ? Padding(
                        padding: EdgeInsets.fromLTRB(
                          AppSpace.m,
                          topInset + AppSpace.m,
                          AppSpace.m,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            header,
                            const SizedBox(height: AppSpace.m),
                            const InDevelopmentNotice(),
                          ],
                        ),
                      )
                    : SizedBox(
                        height: narrowMapHeight,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: MapPreview(
                                onTap: () {
                                  context.go('/map?island=$islandId');
                                },
                                islandId: islandId,
                                height: narrowMapHeight,
                                frameless: true,
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(28),
                                ),
                                expandButtonBottom: 16,
                                attributionMargin: 16,
                                activePaths: const {'/', '/home'},
                              ),
                            ),
                            Positioned(
                              top: topInset + 8,
                              left: 12,
                              right: 12,
                              child: header,
                            ),
                          ],
                        ),
                      ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isStub) const SizedBox(height: AppSpace.m),
                      notices,
                      if (!isStub) continueAndProgress,
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppSpace.m,
                  0,
                  AppSpace.m,
                  // Контент прокручивается под парящей капсулой,
                  // но последний элемент должен вставать выше неё.
                  NavigationShell.contentBottomInset(context),
                ),
                sliver: SliverMainAxisGroup(
                  slivers: buildHomeListSlivers(
                    context: context,
                    ref: ref,
                    model: model,
                    islandId: islandId,
                    favorites: favorites,
                    listened: listened,
                    entrancePlayed: entrancePlayed,
                    islandFilterOn: islandFilterOn,
                    hasTrailSection: hasTrailSection,
                    hikingForbidden: hikingForbidden,
                    trailsHasError: trailsAsync.hasError,
                    trailsIsLoading: trailsAsync.isLoading,
                    poisIsLoading: poisAsync.isLoading,
                    trailsCount: trails.length,
                    trailNotice: manifestAsync.value?.trailNotice,
                    isBoat: manifestAsync.value?.isBoat == true,
                    boatSpeedKmh:
                        manifestAsync.value?.effectiveBoatSpeedKmh ?? 8.0,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

}

