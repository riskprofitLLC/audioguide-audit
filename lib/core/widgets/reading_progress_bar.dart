import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// Тонкая полоса прогресса чтения статьи под статус-баром.
///
/// Слушает [progress] (0..1) без перестройки всей страницы:
/// значение обновляет скролл-слушатель деталей точки.
class ReadingProgressBar extends StatelessWidget {
  const ReadingProgressBar({
    super.key,
    required this.progress,
    this.semanticLabel,
  });

  final ValueListenable<double> progress;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return IgnorePointer(
      child: Semantics(
        label: semanticLabel,
        child: SizedBox(
          height: 3,
          child: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (context, value, _) {
              final fraction = value.clamp(0.0, 1.0);

              return FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fraction,
                child: ColoredBox(color: palette.accent),
              );
            },
          ),
        ),
      ),
    );
  }
}
