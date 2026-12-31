import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:video_player/video_player.dart';

import '../../../../l10n/l10n.dart';
import '../../../../app/theme.dart';
import '../../../../core/utils/format.dart';
import '../../../../core/widgets/skeleton.dart';
import 'image_placeholder.dart';

/// Слайд галереи с видео: тёмный фон, кнопка воспроизведения
/// и прогресс-бар. Видео запускается автоматически, когда слайд
/// становится активной страницей галереи ([active] == true),
/// и ставится на паузу, когда уходит. Тап — play/pause.
class VideoSlide extends StatefulWidget {

  const VideoSlide({
    super.key,
    required this.assetPath,
    required this.borderRadius,
    required this.active,
  });


  final String assetPath;

  final double borderRadius;

  /// Активная ли это страница галереи (текущий слайд).
  final bool active;


  @override
  State<VideoSlide> createState() => VideoSlideState();
}


class VideoSlideState extends State<VideoSlide> {

  VideoPlayerController? _controller;

  bool _initialized = false;

  bool _failed = false;


  @override
  void initState() {

    super.initState();

    _init();
  }


  Future<void> _init() async {

    final controller = VideoPlayerController.asset(widget.assetPath);

    try {

      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _initialized = true;
      });

      // Видео запускается автоматически, если слайд уже активен.
      if (widget.active) {
        await controller.play();
      }

    } catch (_) {

      // Сначала показываем заглушку — dispose может не завершиться
      // в тестовой среде без платформенного плагина.
      if (mounted) {
        setState(() {
          _failed = true;
        });
      }

      // Не даём утечь платформенному ресурсу при неудачной инициализации.
      try {
        await controller.dispose();
      } catch (_) {
        // Контроллер мог не создаться — игнорируем.
      }
    }
  }


  @override
  void didUpdateWidget(VideoSlide oldWidget) {

    super.didUpdateWidget(oldWidget);

    final controller = _controller;

    if (controller == null || !_initialized) {
      return;
    }

    if (widget.active && !oldWidget.active) {

      controller.play();

    } else if (!widget.active && oldWidget.active) {

      controller.pause();
    }
  }


  @override
  void dispose() {

    _controller?.dispose();

    super.dispose();
  }


  @override
  Widget build(BuildContext context) {

    if (_failed) {

      return ImagePlaceholder(
        message: appL10n(context).videoUnavailable,
      );
    }

    final controller = _controller;

    if (!_initialized || controller == null) {
      // Загрузка — в языке «бумажных» скелетонов (B3, 11-й
      // проход): фон sandLight + волна + глиф play, а не
      // чёрный экран со стандартным спиннером.
      return Stack(
        fit: StackFit.expand,
        children: [
          const SkeletonBox(radius: 0),
          Center(
            child: Icon(
              LucideIcons.play,
              size: 36,
              color: AppPalette.of(context).onSurfaceMuted,
            ),
          ),
        ],
      );
    }

    return Semantics(
      button: true,
      label: controller.value.isPlaying
          ? appL10n(context).pauseVideo
          : appL10n(context).playVideo,
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {

        if (controller.value.isPlaying) {
          controller.pause();
        } else {
          controller.play();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: controller.value.aspectRatio,
              child: VideoPlayer(controller),
            ),
          ),

          if (!controller.value.isPlaying)

            Center(
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  // Скрим — роль, не голый чёрный (B1, 11-й проход).
                  color: AppColors.scrimDark.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.play,
                  color: AppColors.onScrim,
                  size: 36,
                ),
              ),
            ),

          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _VideoProgress(controller),
          ),
        ],
      ),
      ),
    );
  }
}


/// Прогресс-бар видео с подписью времени.
class _VideoProgress extends StatelessWidget {

  const _VideoProgress(this.controller);


  final VideoPlayerController controller;


  @override
  Widget build(BuildContext context) {

    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) {

        final duration = value.duration;

        if (duration == Duration.zero) {
          return const SizedBox.shrink();
        }

        final position = value.position;

        return Container(
          color: AppColors.scrimDark.withValues(alpha: 0.55),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              LinearProgressIndicator(
                value: (position.inMilliseconds /
                        duration.inMilliseconds)
                    .clamp(0.0, 1.0),
                backgroundColor: AppColors.onScrim.withValues(alpha: 0.25),
                color: AppColors.onScrim,
                minHeight: 3,
              ),

              const SizedBox(height: 4),

              Text(
                '${formatDuration(position)} / ${formatDuration(duration)}',
                style: AppText.label.copyWith(
                  color: AppColors.onScrim,
                ),
              ),
            ],
          ),
        );
      },
    );
  }


}

