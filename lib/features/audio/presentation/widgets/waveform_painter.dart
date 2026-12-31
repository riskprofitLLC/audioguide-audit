import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme.dart';
import '../../../../l10n/l10n.dart';

/// Декоративная волна с прогрессом и перемоткой.
class Waveform extends StatelessWidget {

  const Waveform({
    super.key,
    required this.wave,
    required this.fraction,
    required this.playing,
    required this.semanticsValue,
    required this.increasedValue,
    required this.decreasedValue,
    required this.animation,
    required this.onTapSeek,
    required this.onDragChange,
    required this.onDragEnd,
    required this.onDragCancel,
    required this.onIncrease,
    required this.onDecrease,
  });


  final List<double> wave;

  final double fraction;

  final bool playing;

  /// Строка позиции для скринридера («01:15 из 02:40», B12).
  /// `null` — длительность ещё не известна: value/increased/
  /// decreased обязаны быть пустыми ОДНОВРЕМЕННО (assert фреймворка).
  final String? semanticsValue;

  /// Подписи для onIncrease/onDecrease (±10 секунд): фреймворк
  /// требует парные value/increasedValue у слайдера (P1-2,
  /// 7-й проход).
  final String? increasedValue;

  final String? decreasedValue;

  /// «Живая» волна: пока тикер идёт, художник перерисовывается
  /// сам через repaint-листенер — без setState на кадр.
  final Animation<double> animation;

  /// Перемотка по тапу (доля дорожки 0..1).
  final ValueChanged<double> onTapSeek;

  /// Предпросмотр во время перетаскивания (доля дорожки 0..1).
  final ValueChanged<double> onDragChange;

  /// Конец перетаскивания — перемотка в точку отпускания.
  final VoidCallback onDragEnd;

  /// Перетаскивание перехвачено другим жестом (скроллом).
  final VoidCallback onDragCancel;

  /// Управление скринридером (TalkBack): ±10 секунд без жестов
  /// (P1-2, 7-й проход) — слайдер без этих колбэков был
  /// неуправляемым для доступности.
  final VoidCallback onIncrease;

  final VoidCallback onDecrease;


  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    final playedColor = palette.info;

    // Контраст волны: песок на белой карточке давал ≈1.4:1 —
    // неактивная часть почти не читалась. Теперь приглушённый
    // onSurfaceMuted (≥4.5:1), пройденная — info палитры.
    final idleColor = palette.onSurfaceMuted;

    return Semantics(
      label: appL10n(context).trackSemantics,
      slider: true,
      // B12: скринридер объявляет позицию во времени, а не
      // сухой процент.
      value: semanticsValue,
      increasedValue: increasedValue,
      decreasedValue: decreasedValue,
      onIncrease: onIncrease,
      onDecrease: onDecrease,
      child: LayoutBuilder(
        builder: (context, constraints) {

          final width = constraints.maxWidth;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Тап — перемотка сразу, по отпусканию (чтобы нажатие,
            // переходящее в перетаскивание, не давало лишний seek).
            onTapUp: (details) =>
                _tapAt(width, details.localPosition.dx),
            // Перетаскивание — только предпросмотр: реальная
            // перемотка один раз в конце, иначе очередь seek-ов
            // отстаёт от пальца и цифра «залипает».
            onHorizontalDragStart: (details) =>
                _previewAt(width, details.localPosition.dx),
            onHorizontalDragUpdate: (details) =>
                _previewAt(width, details.localPosition.dx),
            onHorizontalDragEnd: (_) => onDragEnd(),
            onHorizontalDragCancel: onDragCancel,
            child: SizedBox(
              height: 56,
              child: CustomPaint(
                size: Size(width, 56),
                painter: WavePainter(
                  wave: wave,
                  fraction: fraction,
                  playing: playing,
                  animation: animation,
                  playedColor: playedColor,
                  idleColor: idleColor,
                  width: width,
                ),
              ),
            ),
          );
        },
      ),
    );
  }


  void _previewAt(
    double width,
    double dx,
  ) {

    if (width <= 0) {

      return;
    }

    onDragChange((dx / width).clamp(0.0, 1.0));
  }


  void _tapAt(
    double width,
    double dx,
  ) {

    if (width <= 0) {

      return;
    }

    onTapSeek((dx / width).clamp(0.0, 1.0));
  }
}


/// Отрисовщик волны.
class WavePainter extends CustomPainter {

  WavePainter({
    required this.wave,
    required this.fraction,
    required this.playing,
    required this.animation,
    required this.playedColor,
    required this.idleColor,
    required this.width,
  }) : super(repaint: animation);


  final List<double> wave;

  final double fraction;

  final bool playing;

  /// Фаза «живой» волны (0..1 за период).
  final Animation<double> animation;

  final Color playedColor;

  final Color idleColor;

  final double width;


  @override
  void paint(
    Canvas canvas,
    Size size,
  ) {

    final barCount = wave.length;

    final gap = 3.0;

    final barWidth = (width - gap * (barCount - 1)) / barCount;

    // Индекс столбика под плейхедом.
    final playheadIndex = (fraction * barCount).round();

    final paint = Paint();

    for (var i = 0; i < barCount; i++) {

      var barHeight =
          wave[i] * size.height;

      // «Живое дыхание»: столбики в окне ±6 от плейхеда
      // плавно колышутся, пока идёт воспроизведение.
      if (playing &&
          (i - playheadIndex).abs() <= 6) {

        final sway = 1 +
            0.14 *
                math.sin(
                  animation.value * 2 * math.pi + i * 0.7,
                );

        barHeight =
            (barHeight * sway).clamp(0.0, size.height);
      }

      final x = i * (barWidth + gap);

      final y = (size.height - barHeight) / 2;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, barWidth, barHeight),
        Radius.circular(barWidth / 2),
      );

      final centerX = x + barWidth / 2;

      final isPlayed = centerX / width <= fraction;

      paint.color = isPlayed
          ? playedColor
          : idleColor;

      canvas.drawRRect(rect, paint);
    }

    // Плейхед — белая точка с тонкой обводкой.
    if (fraction > 0.001 && fraction < 1.0) {

      final playheadX = fraction * width;

      final center = Offset(playheadX, size.height / 2);

      paint.style = PaintingStyle.fill;

      paint.color = AppColors.onScrim;

      canvas.drawCircle(center, 4.5, paint);

      paint.style = PaintingStyle.stroke;

      paint.strokeWidth = 1.2;

      paint.color = playedColor;

      canvas.drawCircle(center, 4.5, paint);
    }
  }


  @override
  bool shouldRepaint(covariant WavePainter oldDelegate) {

    return oldDelegate.fraction != fraction ||
        oldDelegate.playing != playing ||
        oldDelegate.wave != wave ||
        oldDelegate.playedColor != playedColor ||
        oldDelegate.idleColor != idleColor;
  }
}


