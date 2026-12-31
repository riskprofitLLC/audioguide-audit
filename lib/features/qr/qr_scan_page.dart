import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/overlay_tracker.dart';
import '../../app/theme.dart';
import '../../core/widgets.dart';
import 'qr_poi_parser.dart';

/// Полноэкранный сканер QR-кодов точек аудиогида.
///
/// Сканирует печатные QR (tool/gen_qr.py) и открывает страницу
/// точки: `https://ednar.duckdns.org/audioguide/#/poi/poi-08?island=gemiler`
/// → роут `/poi/poi-08?island=gemiler`.
Future<void> showQrScanner(BuildContext context) async {
  // TASK V/R2d: сканер — единственная модальная поверхность:
  // открытие гасит чужую открытую шторку.
  final parentId = ActiveModalScope.maybeIdOf(context);

  // Чужие поверхности гасятся ДО push и их закрывание ЖДЁТСЯ:
  // push в навигатор с незавершённой анимацией pop отменяет pop,
  // и две поверхности остаются в дереве (эталон — showAppBottomSheet).
  final pendingClose = closeUnrelatedModalSurfaces(parentId);

  if (pendingClose != null) {
    await pendingClose;

    if (!context.mounted) {
      return;
    }
  }

  final surfaceId = beginSingleModalSurface(context);

  try {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ActiveModalScope(
          surfaceId: surfaceId,
          child: const QrScanPage(),
        ),
        fullscreenDialog: true,
      ),
    );
  } finally {
    endSingleModalSurface(surfaceId);
  }
}

class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final MobileScannerController _controller = MobileScannerController();

  /// Защита от повторного срабатывания одного и того же кода.
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) {
      return;
    }

    // Решение «какой роут открывать по кадру» — чистая функция
    // (routeFromBarcodeCapture), покрытая юнит-тестом.
    final route = routeFromBarcodeCapture(capture.barcodes);

    if (route == null) {
      return;
    }

    _handled = true;

    // Роутер захватываем ДО pop: после него context деактивирован.
    final router = GoRouter.of(context);

    Navigator.of(context).pop();

    router.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final l10n = appL10n(context);

    return Scaffold(
      backgroundColor: palette.surface,
      appBar: AppBar(
        title: Text(l10n.scanQrTitle),
        actions: [
          GlassIconButton(
            icon: LucideIcons.x,
            tooltip: l10n.close,
            onTap: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            // A6: нет разрешения на камеру или самой камеры — раньше
            // виджет молча рисовал чёрный экран. Показываем общее
            // пустое состояние (StatePlaceholder), новой логики нет.
            errorBuilder: (context, error) {
              final denied = error.errorCode ==
                  MobileScannerErrorCode.permissionDenied;

              return StatePlaceholder(
                icon: LucideIcons.scanLine,
                title: l10n.scannerBroken,
                description: denied
                    ? l10n.cameraDenied
                    : l10n.cameraUnavailable,
              );
            },
          ),
          // Затемнение с «окном» сканирования поверх.
          IgnorePointer(
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(
                // A6: роль палитры вместо Colors.black.
                AppColors.scrimDark.withValues(alpha: 0.55),
                BlendMode.srcOut,
              ),
              child: Stack(
                children: [
                  // A6: роль палитры вместо Colors.black.
                  Container(
                    decoration: const BoxDecoration(
                      color: AppColors.scrimDark,
                      backgroundBlendMode: BlendMode.dstOut,
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 240,
                      height: 240,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: palette.accent,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.card),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 48,
            child: Text(
              l10n.scanHint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.onScrim,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
