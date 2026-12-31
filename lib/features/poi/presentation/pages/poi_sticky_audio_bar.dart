import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/overlay_tracker.dart' show FullAudioSurface;
import '../../../../app/theme.dart';
import '../../../../core/utils/format.dart';
import '../../../../core/widgets.dart';
import '../../../../l10n/l10n.dart';
import '../../../../features/audio/presentation/widgets/track_state.dart';
import '../../../../features/audio/providers/audio_player_provider.dart';

/// Липкая панель аудио страницы POI (D5, замечание Sonnet):
/// когда плеер статьи уехал за верх экрана, управление остаётся
/// под пальцем — play/pause и время на «стеклянной» пилюле.
///
/// Показывается ТОЛЬКО пока звучит (или на паузе) трек ЭТОЙ
/// точки: глобальный мини-плеер на своей странице скрыт, а
/// панель не конкурирует с HomeButton (right:12 — панель
/// кончается на 76).
class PoiStickyAudioBar extends ConsumerStatefulWidget {
  const PoiStickyAudioBar({
    super.key,
    required this.assetPath,
    this.sentencePaths = const [],
    this.sentenceDurations,
    this.totalDuration,
  });

  /// Ассет трека этой точки.
  final String assetPath;

  /// Файлы-предложения трека (посегментная озвучка).
  final List<String> sentencePaths;

  /// Длительности предложений из языкового пакета (M11).
  final List<Duration?>? sentenceDurations;

  /// Точная длительность трека из poi.json.
  final Duration? totalDuration;

  @override
  ConsumerState<PoiStickyAudioBar> createState() =>
      PoiStickyAudioBarState();
}

class PoiStickyAudioBarState extends ConsumerState<PoiStickyAudioBar> {
  bool _playing = false;

  Duration? _position;

  Duration? _duration;

  /// Смена файла: панель привязана к треку ЭТОЙ точки (баг 5,
  /// замечания Sonnet) — при старте другого файла она исчезает,
  /// при возврате — появляется снова.
  String? _file;

  late final TrackStateWatcher _track;

  /// Панель — тоже поверхность большого плеера этого трека: пока она
  /// на экране, мини-плеер молчит (TASK MINI-PLAYER-DUP, рецидив:
  /// плеер статьи мог уйти из реестра, а панель остаться).
  late FullAudioSurface _fullAudioSurface;

  @override
  void initState() {
    super.initState();

    _fullAudioSurface = FullAudioSurface(widget.assetPath);

    _track = TrackStateWatcher(
      service: ref.read(audioPlayerServiceProvider),
      onUpdate: _onTrackUpdate,
    );

    _syncFromTrack();
  }

  void _onTrackUpdate() {
    if (!mounted) {
      return;
    }

    _syncFromTrack();

    setState(() {});
  }

  void _syncFromTrack() {
    _playing = _track.playing;

    _position = _track.position;

    _duration = _track.duration;

    _file = _track.currentFile;
  }

  @override
  void didUpdateWidget(covariant PoiStickyAudioBar oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.assetPath != widget.assetPath) {
      // Страница переиспользована для другой точки — перерегистрируем
      // поверхность на новый трек.
      _fullAudioSurface.close();
      _fullAudioSurface = FullAudioSurface(widget.assetPath);
    }
  }

  @override
  void dispose() {
    _fullAudioSurface.close();

    _track.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Точка перестала звучать (стоп/другой трек) — панель тихо
    // исчезает, не перекрывая контент. Живой файл — из вотчера
    // (баг 5): подписка на currentFileStream, а не снапшот.
    if (_file != widget.assetPath) {
      return const SizedBox.shrink();
    }

    final position = _position ?? Duration.zero;

    final duration = _duration;

    final timeLabel = duration == null || duration <= Duration.zero
        ? formatDuration(position)
        : '${formatDuration(position)} / ${formatDuration(duration)}';

    final palette = AppPalette.of(context);

    return FloatingPill(
      tone: FloatingPillTone.info,
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
      leading: Semantics(
        button: true,
        label: _playing ? appL10n(context).pause : appL10n(context).listen,
        child: IconButton(
          onPressed: () => toggleTrackPlayback(
            context,
            ref,
            playing: _playing,
            assetPath: widget.assetPath,
            sentencePaths: widget.sentencePaths,
            sentenceDurations: widget.sentenceDurations,
            totalDuration: widget.totalDuration,
          ),
          icon: Icon(
            _playing ? LucideIcons.pause : LucideIcons.play,
            size: 18,
            color: palette.onSurface,
          ),
          style: IconButton.styleFrom(
            backgroundColor: palette.sandLight,
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
          ),
        ),
      ),
      gap: 8,
      child: Text(
        timeLabel,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: palette.onSurface,
            ),
      ),
    );
  }
}
