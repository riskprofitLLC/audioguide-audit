import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../../app/navigation/navigation_shell.dart';
import '../../../../app/theme.dart';
import '../../../../core/utils/decode_size.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../features/content/models/region_catalog.dart';
import 'fullscreen_gallery.dart';

/// Сетка «Все фото (N)» (B3.6): ленивый SliverGrid в 3 колонки,
/// тап по кадру — полноэкранный просмотр с этого кадра.
Future<void> showPhotoGridSheet(
  BuildContext context, {
  required List<String> imagePaths,
  required String islandId,
  String? semanticLabel,
}) {
  // Единый каркас шторки (B2, 10-й проход): ручка, шапка,
  // радиус, регистрация в modalSheetOpenCount (A3).
  return showAppBottomSheet(
    context,
    title: appL10n(context).allPhotosTitle(imagePaths.length),
    heightFactor: 0.92,
    expandBody: true,
    builder: (sheetContext) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          NavigationShell.sheetBottomInset(sheetContext),
        ),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: imagePaths.length,
        itemBuilder: (context, index) {
          final imagePath = imagePaths[index];

          final assetPath =
              '${locationAssetBase(islandId)}/images/$imagePath';

          return Semantics(
            button: true,
            label: appL10n(context).photoCounter(index + 1, imagePaths.length),
            child: GestureDetector(
            onTap: () => unawaited(
              showFullscreenGallery(
                context,
                imagePaths: imagePaths,
                islandId: islandId,
                initialPage: index,
                semanticLabel: semanticLabel,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.tile),
              child: Image.asset(
                assetPath,
                fit: BoxFit.cover,
                // Миниатюра сетки не декодирует полноразмерное фото
                // (~1200 px) — режем по трети ширины экрана (E).
                cacheWidth: decodeWidthPx(
                  context,
                  MediaQuery.sizeOf(context).width / 3,
                ),
                // B4 (10-й проход): без прыжков раскладки — скелетон
                // до первого кадра, как в карусели ImageGallery.
                frameBuilder: skeletonFrameBuilder,
                errorBuilder: (_, _, _) => Builder(
                  builder: (context) => Container(
                    color: AppPalette.of(context).sandLight,
                  ),
                ),
              ),
            ),
            ),
          );
        },
      );
    },
  );
}

