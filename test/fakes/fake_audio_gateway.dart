import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'package:island_guide/features/audio/services/audio_gateway.dart';

/// Фейковый шлюз аудио для тестов без платформенных каналов.
class FakeAudioGateway implements AudioGateway {
  /// Присылать ли в stop() повторное completed (эхо web): just_audio
  /// на web именно так «двоит» завершение файла.
  bool echoCompletedOnStop;

  FakeAudioGateway({this.echoCompletedOnStop = true});

  final List<String> loaded = [];
  int playCalls = 0;
  int stopCalls = 0;
  bool failSetAsset = false;

  /// Падает при следующем вызове play() (автоплей-блокировка web):
  /// ошибка старта обязана пробрасываться в сервис, а не глотаться.
  bool failPlay = false;

  /// Падает только при следующем вызове setAsset (удобно для
  /// проверки отката к прежнему файлу после неудачной загрузки).
  bool failSetAssetOnce = false;

  /// Гейт следующего setAsset (Б12): если задан, setAsset не
  /// завершается, пока тест не «откроет» гейт — эмулирует
  /// событие длительности нового файла, приходящее ДО
  /// завершения загрузки (баг 9, замечания Sonnet).
  Completer<void>? nextSetAssetGate;

  /// Гейт следующего stop(): окно, когда currentFile уже новый,
  /// ассет в плеере — ещё старый, и «запаздывающее» событие
  /// длительности старого файла обязано гаситься фильтром (Б12).
  Completer<void>? nextStopGate;

  final _stateCtrl = StreamController<PlayerState>.broadcast();
  final _positionCtrl = StreamController<Duration>.broadcast();
  final _durationCtrl = StreamController<Duration?>.broadcast();

  /// Скачка удалённого аудио (S4): в тестах не эмулируется, но
  /// гейтвей обязан отдавать listenable.
  final ValueNotifier<bool> remoteFetch = ValueNotifier(false);

  @override
  ValueListenable<bool> get remoteFetchListenable => remoteFetch;

  bool _playing = false;

  /// Последнее отданное состояние: эхо stop() повторяет именно его.
  ProcessingState _lastProcessing = ProcessingState.idle;

  @override
  Stream<PlayerState> get playerStateStream => _stateCtrl.stream;

  @override
  Stream<Duration> get positionStream => _positionCtrl.stream;

  @override
  Stream<Duration?> get durationStream => _durationCtrl.stream;

  @override
  bool get playing => _playing;

  @override
  Future<void> setAsset(String path) async {
    if (failSetAsset || failSetAssetOnce) {
      failSetAssetOnce = false;
      throw StateError('setAsset failed');
    }

    final gate = nextSetAssetGate;

    if (gate != null) {
      nextSetAssetGate = null;

      await gate.future;
    }

    loaded.add(path);
    _playing = false;
    _emit(playing: false, processing: ProcessingState.loading);
  }

  @override
  Future<void> play() async {
    playCalls += 1;

    if (failPlay) {
      throw StateError('play blocked');
    }

    _playing = true;
    _emit(playing: true, processing: ProcessingState.ready);
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _emit(playing: false, processing: ProcessingState.ready);
  }

  @override
  Future<void> stop() async {
    final stopGate = nextStopGate;

    if (stopGate != null) {
      nextStopGate = null;

      await stopGate.future;
    }

    stopCalls += 1;
    // Эхо web: pause() внутри stop() повторяет ТЕКУЩЕЕ состояние —
    // на web оно съедало каждое второе предложение (35-й проход).
    if (echoCompletedOnStop &&
        _lastProcessing == ProcessingState.completed) {
      // playing уже false: платформа остановлена, а processingState
      // держит прежнее completed.
      _emit(playing: false, processing: ProcessingState.completed);
    }
    _playing = false;
    _emit(playing: false, processing: ProcessingState.idle);
  }

  final List<Duration> seeks = [];

  /// Падает ли следующий seek (M6 аудита: ошибка обязана дойти до UI,
  /// чтобы оптимистичная позиция после seek откатилась).
  bool failSeekOnce = false;

  @override
  Future<void> seek(Duration position) async {
    if (failSeekOnce) {
      failSeekOnce = false;
      throw StateError('seek failed');
    }
    seeks.add(position);
  }

  final List<double> speeds = [];

  @override
  Future<void> setSpeed(double speed) async {
    speeds.add(speed);
  }

  final List<double> volumes = [];

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
  }

  @override
  Future<void> dispose() async {
    await _stateCtrl.close();
    await _positionCtrl.close();
    await _durationCtrl.close();
  }

  void _emit({
    required bool playing,
    required ProcessingState processing,
  }) {
    _lastProcessing = processing;
    _stateCtrl.add(
      PlayerState(
        playing,
        processing,
      ),
    );
  }

  void emitDuration(Duration duration) {
    _durationCtrl.add(duration);
  }

  void emitPosition(Duration position) {
    _positionCtrl.add(position);
  }

  /// Эмулирует естественное завершение трека на web: just_audio
  /// при `completed` НЕ сбрасывает playing (он остаётся true до
  /// pause/stop), поэтому состояние приходит как (playing: true,
  /// completed).
  void emitCompleted() {
    _playing = true;
    _emit(playing: true, processing: ProcessingState.completed);
  }

  /// Эмулирует возврат плеера в ready после перемотки с конца:
  /// ExoPlayer/HTML выходят из ended, когда позиция уходит
  /// с конца файла.
  void emitReady({bool playing = false}) {
    _playing = playing;
    _emit(playing: playing, processing: ProcessingState.ready);
  }
}
