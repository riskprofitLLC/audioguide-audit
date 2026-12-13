// Дополнительное покрытие ImageGallery: клавиатурная навигация,
// кнопки-стрелки, плитка «Все фото» → сетка → полноэкранный просмотр.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:island_guide/features/content/presentation/widgets/image_gallery.dart';

void main() {

  testWidgets('кнопка-стрелка листает вперёд', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ImageGallery(
            imagePaths: ['poi-01-1.jpg', 'poi-01-2.jpg'],
            islandId: 'gemiler',
            height: 200,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final center = tester.getCenter(find.byType(ImageGallery));
    await tester.sendEventToBinding(PointerHoverEvent(position: center, kind: PointerDeviceKind.mouse));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(LucideIcons.chevronRight));
    await tester.pumpAndSettle();

    expect(find.text('2 / 2'), findsOneWidget);

    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('плитка «Все фото» открывает сетку и полноэкранный просмотр',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ImageGallery(
            imagePaths: ['poi-01-1.jpg', 'poi-01-2.jpg', 'poi-01-3.jpg'],
            islandId: 'gemiler',
            height: 200,
            maxCarouselFrames: 2,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Плитка «Все фото» — последний кадр карусели: листаем к ней.
    final center = tester.getCenter(find.byType(ImageGallery));
    await tester.sendEventToBinding(
      PointerHoverEvent(position: center, kind: PointerDeviceKind.mouse),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.chevronRight));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.chevronRight));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Все фото'));
    await tester.pumpAndSettle();

    // Сетка открылась.
    expect(find.text('Все фото (3)'), findsOneWidget);

    // Тап по первому кадру сетки — полноэкранный просмотр.
    final gridImages = find.byType(Image);
    expect(gridImages, findsWidgets);
    await tester.tap(gridImages.first);
    await tester.pumpAndSettle();

    // Полноэкранный просмотр показывает счётчик кадров.
    expect(find.textContaining('/ 3'), findsWidgets);

    debugDefaultTargetPlatformOverride = null;
  });
}
