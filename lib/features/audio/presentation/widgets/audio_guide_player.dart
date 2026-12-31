import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../../app/overlay_tracker.dart';
import 'track_card.dart';

export 'track_card.dart' show kPlaybackSpeeds, playbackSpeedLabel;
export 'waveform_painter.dart' show WavePainter;
import '../../../settings/providers/settings_providers.dart';
import '../../providers/audio_player_provider.dart';


/// Плеер голосового гида с визуальной звуковой дорожкой.
///
/// Показывает декоративную волну (массив столбиков) с прогрессом
/// воспроизведения, позволяет перематывать в любое место тапом
/// или перетаскиванием по дорожке, а также стрелками ±10 секунд.

class AudioGuidePlayer extends ConsumerStatefulWidget {

  const AudioGuidePlayer({
    super.key,
    required this.assetPath,
    this.sentencePaths = const [],
    this.sentenceDurations,
    this.totalDuration,
    this.audioMs,
    this.wave,
  });


  /// Путь к ассету аудио (например,
  /// `content/gemiler/audio/poi-01.mp3`).
  final String assetPath;

  /// Пути файлов-предложений трека (посегментная озвучка); пусто —
  /// единый файл.
  final List<String> sentencePaths;

  /// Длительности предложений из языкового пакета (M11), параллельно
  /// [sentencePaths]; null для бандловых ассетов.
  final List<Duration?>? sentenceDurations;

  /// Точная длительность трека (audioMs точки).
  final Duration? totalDuration;


  /// Длительность аудио из poi.json (A8, 8-й проход): плеер
  /// показывает её сразу, не грузя весь mp3 через rootBundle
  /// ради цифры (на web — двойная загрузка вместе с плеером).
  final int? audioMs;


  /// Огибающая громкости (base64, B5) — реальная волна дорожки.
  final String? wave;


  @override
  ConsumerState<AudioGuidePlayer> createState() =>
      _AudioGuidePlayerState();
}


class _AudioGuidePlayerState extends ConsumerState<AudioGuidePlayer> {

  /// Какой файл сейчас загружен в глобальный плеер. Состояние
  /// плеера глобальное, поэтому дорожка учитывает только события,
  /// относящиеся к своему файлу: если фоном (автогидом) запущен
  /// другой трек, этот плеер не должен показывать его прогресс.
  String? _currentFile;

  bool _ownPlaying = false;

  bool _ownCompleted = false;

  StreamSubscription<PlayerState>? _stateSub;

  StreamSubscription<String?>? _fileSub;

  /// Большой плеер этого трека на экране: мини-плеер молчит, пока
  /// трек показан здесь (жалоба владельца — два плеера сразу).
  late FullAudioSurface _fullAudioSurface;


  @override
  void initState() {

    super.initState();

    _fullAudioSurface = FullAudioSurface(widget.assetPath);

    final service =
        ref.read(audioPlayerServiceProvider);

    _currentFile = service.currentFile;

    // Автогид мог запустить (или дослушать) этот файл ещё ДО
    // создания виджета: поток состояния не реплеит прошлые события,
    // поэтому стартовое состояние берём из сервиса синхронно —
    // иначе кнопка показывала бы «Play», пока трек уже звучит.
    _ownPlaying = service.isPlaying && !service.isCompleted;

    _ownCompleted = service.isCompleted;

    _stateSub = service.playerStateStream.listen((state) {

      if (!mounted) {

        return;
      }

      setState(() {

        _ownPlaying = state.playing;

        _ownCompleted =
            state.processingState == ProcessingState.completed;
      });
    });

    _fileSub = service.currentFileStream.listen((file) {

      if (!mounted) {

        return;
      }

      setState(() {

        _currentFile = file;
      });
    });
  }


  @override
  void didUpdateWidget(covariant AudioGuidePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.assetPath != widget.assetPath) {
      // Виджет переиспользован для другого трека (шторка «Сейчас
      // играет»): перерегистрируем поверхность и сбрасываем состояние.
      _fullAudioSurface.close();
      _fullAudioSurface = FullAudioSurface(widget.assetPath);

      final service = ref.read(audioPlayerServiceProvider);
      _currentFile = service.currentFile;
      _ownPlaying = service.isPlaying && !service.isCompleted;
      _ownCompleted = service.isCompleted;
    }
  }

  @override
  void dispose() {

    _stateSub?.cancel();

    _fileSub?.cancel();

    _fullAudioSurface.close();

    super.dispose();
  }


  @override
  Widget build(BuildContext context) {

    final service =
        ref.watch(audioPlayerServiceProvider);

    final theme = Theme.of(context);

    // Активна дорожка, только если глобальный плеер загрузил
    // именно её файл.
    final active = _currentFile == widget.assetPath;

    // Пейсист скорости (P2, 7-й проход): первое чтение применяет
    // сохранённую скорость к плееру, смена — пишет настройку.
    ref.watch(playbackSpeedProvider);

    return TrackCard(
      service: service,
      assetPath: widget.assetPath,
      audioMs: widget.audioMs,
      wave: widget.wave,
      sentencePaths: widget.sentencePaths,
      sentenceDurations: widget.sentenceDurations,
      totalDuration: widget.totalDuration,
      onSpeedSelected: (speed) =>
          ref.read(playbackSpeedProvider.notifier).setSpeed(speed),
      // Дослушанный трек — не «играет»: на web just_audio не
      // сбрасывает playing при завершении, иначе кнопка «горела»
      // бы бесконечно.
      playing: active && _ownPlaying && !_ownCompleted,
      active: active,
      completed: active && _ownCompleted,
      theme: theme,
    );
  }
}


