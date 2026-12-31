import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io' show File;

import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../core/widgets/app_bottom_sheet.dart';
import '../../core/widgets/app_snack_bar.dart';

/// Шторка «QR-код точки» (36-й проход): генератор кода ВНУТРИ
/// приложения — раньше QR делал только офлайн-скрипт
/// `tool/gen_qr.py`, и показать код точки с телефона было нечем.
///
/// Код ведёт на ту же страницу POI, что читает сканер
/// (`QrScanPage`), поэтому «показать → отсканировать» — замкнутый
/// круг без компьютера. Сам код можно и ПЕРЕСЛАТЬ картинкой.
Future<void> showPoiQrCodeSheet(
  BuildContext context, {
  required String title,
  required String url,
  required String fileName,
}) {
  return showAppBottomSheet(
    context,
    title: appL10n(context).qrCodePoi,
    maxHeightFactor: 0.85,
    builder: (_) => PoiQrCodeBody(
      title: title,
      url: url,
      fileName: fileName,
    ),
  );
}

/// Имя файла картинки кода при пересылке (по идентификатору точки).
String qrShareFileName(String poiId) {
  return 'qr-$poiId.png';
}

/// Текст, который уходит вместе с картинкой кода.
String qrShareText(String title, String url, [AppLocalizations? l10n]) {
  final guide = l10n?.audioGuideLower ??
      lookupAppLocalizations(const Locale('ru')).audioGuideLower;

  return '$title — $guide\n$url';
}

/// Отправка файлов — платформенный канал в widget-тесте недоступен,
/// поэтому вызов вынесен в поле (подмена только для тестов).
@visibleForTesting
Future<ShareResult> Function(List<XFile> files, {String? text})?
    debugShareXFiles = Share.shareXFiles;

/// Снятие PNG с границы отрисовки — тоже вынесено в поле: реальная
/// кодировка картинки не проходит через FakeAsync widget-теста
/// (`toImage` никогда не завершается), поэтому тест подставляет
/// готовые байты и проверяет именно пересылку.
@visibleForTesting
Future<Uint8List?> Function(GlobalKey boundaryKey)? debugCaptureQrPng;

/// Сборка файла для пересылки — шов для тестов: нативная ветка пишет
/// PNG во временный каталог (имя файла берётся из пути), а в тесте
/// платформенных каналов нет.
@visibleForTesting
Future<XFile> Function(Uint8List bytes, String fileName)? debugBuildQrXFile;

class PoiQrCodeBody extends StatefulWidget {
  const PoiQrCodeBody({
    super.key,
    required this.title,
    required this.url,
    required this.fileName,
  });

  /// Название точки — подпись над кодом и текст пересылки.
  final String title;

  /// Ссылка, закодированная в QR (страница POI).
  final String url;

  /// Имя PNG при пересылке (`qr-poi-XX.png`).
  final String fileName;

  @override
  State<PoiQrCodeBody> createState() => _PoiQrCodeBodyState();
}

class _PoiQrCodeBodyState extends State<PoiQrCodeBody> {
  // Ключ границы отрисовки: из неё снимается PNG для пересылки.
  final GlobalKey _qrKey = GlobalKey();

  bool _sharing = false;

  /// Снимает PNG с отрисованного кода и отдаёт его системе «поделиться».
  Future<void> _shareQr() async {
    if (_sharing) {
      return;
    }

    final l10n = appL10n(context);

    setState(() => _sharing = true);

    try {
      final capturer = debugCaptureQrPng;
      final bytes =
          capturer != null ? await capturer(_qrKey) : await _capturePng();

      if (bytes == null || bytes.isEmpty) {
        _showError();

        return;
      }

      final sender = debugShareXFiles;

      if (sender == null) {
        // Платформа не умеет «поделиться» — не молчим.
        _showError();

        return;
      }

      final builder = debugBuildQrXFile;

      await sender(
        [builder != null
            ? await builder(bytes, widget.fileName)
            : await _qrXFile(bytes)],
        text: qrShareText(widget.title, widget.url, l10n),
      );
    } catch (_) {
      _showError();
    } finally {
      if (mounted) {
        setState(() => _sharing = false);
      }
    }
  }

  void _showError() {
    if (!mounted) {
      return;
    }

    showAppSnackBar(context, appL10n(context).qrShareFailed);
  }

  /// Файл кода для пересылки: на web имя уходит данными, на нативных
  /// платформах оно берётся из пути — поэтому PNG пишем во временный
  /// каталог.
  Future<XFile> _qrXFile(Uint8List bytes) async {
    if (kIsWeb) {
      return XFile.fromData(
        bytes,
        mimeType: 'image/png',
        name: widget.fileName,
      );
    }

    final dir = await getTemporaryDirectory();

    final file = File('${dir.path}/${widget.fileName}');

    await file.writeAsBytes(bytes);

    return XFile(file.path, mimeType: 'image/png');
  }

  /// PNG кода в трёхкратном разрешении — enough для печати стикера.
  Future<Uint8List?> _capturePng() async {
    final boundary =
        _qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;

    if (boundary == null) {
      return null;
    }

    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);

      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return Column(
      key: const ValueKey('poi-qr-body'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: AppText.h3,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          appL10n(context).qrHint,
          style: AppText.body.copyWith(color: palette.onSurfaceMuted),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpace.l),

        // Фон и модули кода — постоянные светлые роли (onScrim /
        // scrimDark), а не палитра темы: в ночной теме тёмный код на
        // тёмном фоне не сканируется, как и стиль карты (всегда
        // светлый по решению владельца).
        Center(
          child: RepaintBoundary(
            key: _qrKey,
            child: Container(
              padding: const EdgeInsets.all(AppSpace.m),
              decoration: BoxDecoration(
                color: AppColors.onScrim,
                borderRadius: BorderRadius.circular(AppRadius.tile),
              ),
              child: QrImageView(
                data: widget.url,
                size: 220,
                backgroundColor: AppColors.onScrim,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: AppColors.scrimDark,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: AppColors.scrimDark,
                ),
                semanticsLabel: appL10n(context).qrCodeSemantics(widget.title),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpace.l),

        // Пересылка самого кода картинкой (36-й проход, доработка):
        // PNG снимается с отрисованной границы, текст — название и
        // ссылка. Пока идёт подготовка, кнопка заблокирована.
        Semantics(
          button: true,
          label: appL10n(context).shareQrCode,
          child: OutlinedButton.icon(
            key: const ValueKey('poi-qr-share'),
            onPressed: _sharing ? null : _shareQr,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              visualDensity: VisualDensity.standard,
            ),
            icon: const Icon(LucideIcons.share2, size: 16),
            label: Text(_sharing ? appL10n(context).preparing : appL10n(context).shareQrCode),
          ),
        ),

        Row(
          children: [
            Icon(
              LucideIcons.link,
              size: 16,
              color: palette.onSurfaceMuted,
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Text(
                widget.url,
                key: const ValueKey('poi-qr-url'),
                style:
                    AppText.caption.copyWith(color: palette.onSurfaceMuted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
