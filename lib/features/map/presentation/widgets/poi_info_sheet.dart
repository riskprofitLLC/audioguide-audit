import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme.dart';
import '../../../../l10n/l10n.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/expandable_text.dart';
import '../../../../core/widgets/info_sheet_scaffold.dart';
import '../../../../features/poi/models/poi.dart';
import '../../../../features/poi/utils/poi_category.dart';
import '../../../../features/poi/utils/poi_title.dart';
import '../../../audio/presentation/widgets/audio_guide_player.dart';
import '../../../content/presentation/widgets/image_gallery.dart';
import '../../../favorites/presentation/widgets/favorite_button.dart';

/// Информационная панель точки интереса.
///
/// Фото, название, описание, кнопка голосового гида и звезда
/// «в избранное» (как на странице деталей POI).

class PoiInfoSheet extends ConsumerWidget {
  const PoiInfoSheet({
    super.key,
    required this.poi,
    required this.islandId,
    this.scrollController,
  });

  final Poi poi;

  final String islandId;

  /// Контроллер прокрутки DraggableScrollableSheet (1d, 12-й
  /// проход). Передан — шторка живёт в режиме «со стопами»:
  /// без капа 70%, размером управляет лист. `null` — прежний
  /// автономный режим с капом.
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return InfoSheetScaffold(
      scrollController: scrollController,
      children: [
        const SizedBox(height: AppSpace.m),

        ImageGallery(
          imagePaths: poi.imagePaths,
          videoPath: poi.videoPath,
          islandId: islandId,
          height: 176,
          borderRadius: AppRadius.snackbar,
          // Как на деталях POI (B3.6): у точек с 40–69
          // фото карусель в шторке листать нереально —
          // 12 кадров + плитка «Все фото (N)».
          maxCarouselFrames: 12,
        ),

        const SizedBox(height: AppSpace.m),

        // Бейджи (номер + категория) — Wrap НАД заголовком:
        // на 360 px в одной строке с названием и звездой им
        // оставалось ~110 px, и название переносилось на
        // 4–5 строк (P1-2, 6-й проход).
        if (poi.number != null || poi.category != null) ...[
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              if (poi.number != null)
                // Пилюля номера — тот же язык бейджей, что и
                // оверлей на миниатюрах списков.
                AppBadge(
                  label: '${poi.number}',
                  variant: AppBadgeVariant.info,
                  semanticLabel: appL10n(context).poiPoint('${poi.number}'),
                ),

              // Бейдж категории + маленький глиф — тот же,
              // что в маркере на карте (P1-3).
              if (poi.category != null)
                AppBadge(
                  label: poiCategoryLabelL10n(appL10n(context), poi.category),
                  icon: null,
                  leading: Image.asset(
                    poiCategoryGlyph(poi.category),
                    width: 12,
                    height: 12,
                    color: poiCategoryGlyphColor(poi.category, context),
                  ),
                ),
            ],
          ),

          const SizedBox(height: AppSpace.xs),
        ],

        // Название + звезда «в избранное» — вторая строка:
        // названию достаётся вся ширина (P1-2).
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                poiTitleForUi(context, poi),
                style: AppText.h2.copyWith(
                ),
              ),
            ),

            const SizedBox(width: AppSpace.xs),

            // Звезда прижата к верхней кромке строки — выровнена
            // с первой строкой названия.
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: FavoriteButton(
                itemId: poi.id,
                islandId: islandId,
              ),
            ),
          ],
        ),

        if (poi.audioPath != null) ...[
          const SizedBox(height: AppSpace.m),

          AudioGuidePlayer(
            assetPath: poi.audioAssetPath(islandId),
            audioMs: poi.audioMs,
            wave: poi.wave,
            // Посегментная озвучка: единого mp3 в контенте нет,
            // играть надо файлы-предложения (как на странице POI).
            sentencePaths: poi.sentenceAssetPaths(islandId),
            sentenceDurations: poi.sentenceDurations(islandId),
            totalDuration: poi.audioMs == null || poi.audioMs! <= 0
                ? null
                : Duration(milliseconds: poi.audioMs!),
          ),
        ],

        if (poi.description != null) ...[
          const SizedBox(height: AppSpace.m),

          ExpandableText(
            text: poi.description!,
            collapsedLines: 4,
            style: theme.textTheme.bodyMedium,
          ),
        ],

        const SizedBox(height: AppSpace.m),

        // Полная страница точки: шторка закрывается, плеер
        // останавливает код закрытия шторки (map_taps),
        // детали открываются поверх карты (A11).
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonal(
            onPressed: () {
              Navigator.of(context).pop();

              context.push('/poi/${poi.id}?island=$islandId');
            },
            child: Text(appL10n(context).details),
          ),
        ),
      ],
    );
  }
}
