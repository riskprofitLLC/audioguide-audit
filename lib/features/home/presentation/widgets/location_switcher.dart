import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/capitalize.dart';
import '../../../content/utils/catalog_name_ui.dart';

import '../../../../core/utils/logger.dart';
import '../../../../core/widgets/error_state.dart';
import '../../../../l10n/l10n.dart';
import '../../../../features/content/providers/content_providers.dart';
import 'scrollable_chip_rail.dart';


/// Лента переключения локаций внутри текущего региона.
///
/// Показывается под шапкой региона: чипы с названиями локаций
/// (островов и прибрежных зон), входящих в выбранный регион.
/// Текущая локация подсвечена заливкой, длинные названия не
/// обрезаются — лента прокручивается свайпом.
///
/// При смене региона ряд НЕ схлопывается: пока новый список грузится,
/// держим прежние чипы (нетапабельными) и меняем содержимое кроссфейдом;
/// регионы с одной локацией меняют высоту ряда плавно (AnimatedSize).
class LocationSwitcher extends ConsumerStatefulWidget {

  const LocationSwitcher({super.key});


  @override
  ConsumerState<LocationSwitcher> createState() => _LocationSwitcherState();
}


class _LocationSwitcherState extends ConsumerState<LocationSwitcher> {

  /// Последний показанный набор локаций — на время loading нового
  /// региона ряд не исчезает (высота не прыгает, карта не подскакивает).
  List<ChipRailItem>? _lastItems;

  /// Подпись последнего набора — чтобы не планировать postFrame-запись
  /// на каждый build (запись в поле из build — побочный эффект).
  String? _lastItemsSignature;


  @override
  Widget build(BuildContext context) {

    final locationsAsync =
        ref.watch(regionLocationsProvider);

    final currentIslandId =
        ref.watch(currentIslandIdProvider);

    return locationsAsync.when(

      loading: () {

        // Первый показ (ещё нет прежних чипов) — держим место ряда,
        // чтобы вёрстка не прыгала при первой загрузке.
        final items = _lastItems;

        if (items == null || items.length < 2) {

          return const SizedBox(height: 44);
        }

        // Прежние чипы на время загрузки — видны, но не принимают тапы.
        return IgnorePointer(
          child: Opacity(
            opacity: 0.6,
            child: _rail(items, currentIslandId, tappable: false),
          ),
        );
      },

      // Ошибка каталога НЕ молчит (C11): показываем существующее
      // пустое состояние вместо необъяснимого отсутствия чипов.
      error: (error, stack) => StatePlaceholder(
        compact: true,
        icon: LucideIcons.anchor,
        title: appL10n(context).locationsUnavailableTitle,
        description: appL10n(context).locationsUnavailableDesc,
      ),

      data: (locations) {

        if (locations.length < 2) {

          if (_lastItems != null || _lastItemsSignature != null) {
            _lastItemsSignature = null;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _lastItems = null;
              }
            });
          }

          return const SizedBox.shrink();
        }

        final items = [
          for (final location in locations)
            (
              id: location.id,
              // Имя локации — из БД на язык контента; без записи честное
              // «название недоступно», а не русский дубль из бандла.
              label: capitalize(
                catalogNameForUi(context, location.name),
              ),
            ),
        ];

        // Запоминаем набор для ветки loading — вне фазы build.
        final signature = items.map((e) => e.id).join('|');
        if (_lastItemsSignature != signature) {
          _lastItemsSignature = signature;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _lastItems = items;
            }
          });
        }

        // Кроссфейд содержимого ряда при смене региона; высота ряда
        // меняется плавно (регионы с одной локацией скрывают ряд).
        return AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: _rail(
              items,
              currentIslandId,
              tappable: true,
              keyId: locations.first.id,
            ),
          ),
        );
      },
    );
  }


  Widget _rail(
    List<ChipRailItem> items,
    String activeId, {
    required bool tappable,
    String? keyId,
  }) {

    return ScrollableChipRail(
      key: keyId != null ? ValueKey('loc-rail-$keyId') : null,
      items: items,
      activeId: activeId,
      onSelect: tappable ? (locationId) => _select(ref, locationId) : (_) {},
      icon: LucideIcons.anchor,
      // Локации — такие же крупные кнопки, как лента регионов
      // (замечание владельца: чипы локаций были мелкими).
      tall: true,
    );
  }
}


void _select(WidgetRef ref, String locationId) {

  AppLogger.info(
    '[HomePage] location switch -> $locationId',
  );

  ref.read(currentIslandIdProvider.notifier).state = locationId;
}
