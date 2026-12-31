part of 'audio_player_service.dart';

// Очередь предложений посегментной озвучки и замер длительностей:
// вынесено из audio_player_service.dart без изменения логики.

/// F4 (аудит 6): допуск сверки длительности из манифеста пака с
/// фактической (замеренной по байтам/плеером): разница больше
/// 10% от большей длительности И больше 500 мс — считаем расхождением.
bool durationsDifferBeyondTolerance(Duration a, Duration b) {
  final diff = (a - b).abs().inMilliseconds;
  final maxMs =
      a.inMilliseconds > b.inMilliseconds ? a.inMilliseconds : b.inMilliseconds;
  final tolerance = maxMs * 0.1 > 500 ? (maxMs * 0.1).round() : 500;
  return diff > tolerance;
}


/// Куда попадает позиция трека в очереди предложений.
class _QueueTarget {
  const _QueueTarget({
    required this.file,
    required this.index,
    required this.offset,
  });

  final String file;
  final int index;

  /// Сумма длительностей файлов ДО этого.
  final Duration offset;
}


/// Операции над очередью предложений трека (посегментная озвучка).
extension _AudioQueueOps on AudioPlayerService {

  /// Сбрасывает состояние посегментной очереди (общий код stop/play/
  /// prepare): очередь, индекс, смещение, замеры длительностей,
  /// защёлкнутый total. Вызывается при смене трека, чтобы состояние
  /// прежнего трека не протекало в новый.
  void _resetQueueState() {
    _queue = const [];
    _queueIndex = 0;
    _advancing = false;
    _durationsReady = null;
    _queueOffset = Duration.zero;
    _queueDurations.clear();
    _packSourcedDurations.clear();
    _positionSeenForTrack = false;
    _queueDurationsPrefetched = false;
    _latchedTotal = null;
    _lastFilePosition = Duration.zero;
    _totalOverride = null;
  }


  /// Суммарная длительность трека для UI-шкалы.
  ///
  /// N-F5: когда известны длительности всех файлов очереди, берём их
  /// сумму — БЕЗ межпредложенческих пауз (позиция трека `_queueOffset`
  /// растёт по тем же длительностям файлов, поэтому шкала сходится и
  /// доходит до конца). `_totalOverride` (audioMs точки) — оценка на
  /// старте, она ВКЛЮЧАЕТ паузы между предложениями и потому завышена.
  ///
  /// N-F17: общая длительность не должна «прыгать» посреди трека
  /// (сначала оценка audioMs, потом сумма замеренных файлов — 534→496 с).
  /// Поэтому пока локальный prefetch длительностей очереди не завершён,
  /// total вообще не публикуем (null); после prefetch — стабильный фолбэк
  /// на `_totalOverride`, а первое опубликованное непустое значение
  /// фиксируется в `_latchedTotal` и больше не меняется ( длительности
  /// из пака подставлены сразу — шкала с первого кадра идёт по сумме).
  Duration? _totalDuration() {
    if (_queue.isNotEmpty) {
      var sum = Duration.zero;
      var known = true;
      for (final f in _queue) {
        final d = _queueDurations[f];
        if (d == null) {
          known = false;
          break;
        }
        sum += d;
      }
      if (known) return sum;
      // Замер ещё идёт — не публикуем оценку, чтобы total не сменился
      // на сумму файлов по завершении замера (N-F17).
      if (!_queueDurationsPrefetched) return null;
    }
    if (_totalOverride != null) return _totalOverride;
    if (_queue.isEmpty) return null;
    // Очередь ещё не отыграна: показываем длительность текущего
    // файла — иначе UI «замирает» на нуле до конца трека.
    final playing = _queueIndex < _queue.length
        ? _queueDurations[_queue[_queueIndex]]
        : null;
    return playing;
  }

  /// Длительности файлов очереди, известные БЕЗ скачки удалённых файлов.
  ///
  /// На web just_audio присылает durationStream только для первого
  /// файла (35-й проход), поэтому без этого перемотка по треку не
  /// работала: позиция трека всегда попадала в первое предложение,
  /// и звук не менялся. Считаем по байтам (кеш mp3_duration) и
  /// дополняем то, что уже сообщил плеер.
  ///
  /// N3: удалённые файлы языкового пакета (audio-store) здесь НЕ
  /// скачиваем ради длительности — иначе открытие страницы точки
  /// выкачивало бы весь трек целиком. Их длительности либо уже лежат
  /// в _queueDurations из пака (PackAudioFile.durationMs, M11), либо
  /// замеряются лениво на первом seek (_fillRemoteDurationsUpTo).
  ///
  /// N9-A2: при активном/ожидающем remote-паке не трогаем и bundle-файлы.
  Future<void> _prefetchQueueDurations() async {
    // Очередь заменяется целиком (никогда не мутируется на месте) —
    // сверка по идентичности списка O(1) вместо O(n²) contains.
    final queueAtStart = _queue;
    var queueUnchanged = true;
    try {
      if (_remotePackInUse) {
        // Трек будет играть из audio-store; bundle mp3 не качаем (N9-A2).
        return;
      }
      for (final file in queueAtStart) {
        if (_queueDurations.containsKey(file)) continue;
        if (isRemoteAudioPath(resolveAudioUrl(file))) continue;
        Duration? duration;
        try {
          duration = await _durationOf(file);
        } catch (error) {
          // Один битый файл не должен ронять весь замер.
          AppLogger.warning(
            '[AudioPlayerService] длительность $file не измерена: $error',
          );
          continue;
        }
        if (duration == null || duration <= Duration.zero) continue;
        // Очередь могла смениться, пока шло чтение.
        if (!identical(queueAtStart, _queue)) {
          queueUnchanged = false;
          return;
        }
        _recordMeasuredDuration(file, duration);
      }
    } catch (error) {
      // _durationsReady не должен завершаться ошибкой: seek() ждёт его
      // до try — иначе перемотка падала бы без снекбара.
      AppLogger.warning(
        '[AudioPlayerService] замер длительностей очереди не удался: $error',
      );
    } finally {
      // Флаг ставим только если очередь не сменилась во время замера —
      // иначе устаревшее завершение пометит НОВУЮ очередь измеренной.
      if (queueUnchanged && identical(queueAtStart, _queue)) {
        _queueDurationsPrefetched = true;
      }
      _publishDuration();
    }
  }

  /// F4 (аудит 6): фиксирует фактическую длительность файла очереди.
  /// Если в _queueDurations уже лежало значение из пака и оно расходится
  /// с фактическим сверх допуска — берём фактическое, логируем и (пока
  /// по треку не было события позиции) перелатчиваем total.
  void _recordMeasuredDuration(String file, Duration measured) {
    final current = _queueDurations[file];
    if (current == null) {
      _queueDurations[file] = measured;
      return;
    }
    if (!_packSourcedDurations.contains(file)) {
      // Не из пака (локальный prefetch по байтам) — фактическая замеренная
      // заменяет, как раньше: событие платформы авторитетнее оценки.
      _queueDurations[file] = measured;
      return;
    }
    if (durationsDifferBeyondTolerance(current, measured)) {
      AppLogger.warning(
        '[AudioPlayerService] F4: длительность $file из пака '
        '${current.inMilliseconds} мс, фактическая ${measured.inMilliseconds} мс — '
        'берём фактическую',
      );
      _packSourcedDurations.remove(file);
      _queueDurations[file] = measured;
      _relatchTotalIfUntouched();
    }
  }

  /// F4: перелатчивает total по замеренным длительностям, только если по
  /// треку ещё не было события позиции (N-F17: дальше total стабилен).
  void _relatchTotalIfUntouched() {
    if (_positionSeenForTrack || _queue.isEmpty) return;
    var sum = Duration.zero;
    for (final f in _queue) {
      final d = _queueDurations[f];
      if (d == null) return;
      sum += d;
    }
    _latchedTotal = sum;
    _publishDuration();
  }

  /// Ленивая замерка длительностей файлов очереди до позиции [position]
  /// (N3): вызывается на первом seek — скачиваются/читаются только файлы
  /// до целевой позиции, не весь трек. Локальные ассеты сюда не попадают:
  /// их длительности уже посчитаны в _prefetchQueueDurations — кроме
  /// случая N9-A2 (активен remote-пак, prefetch bundle-файлы пропустил):
  /// тогда замеряем их здесь, если трек реально запустили в окне докачки.
  Future<void> _fillRemoteDurationsUpTo(Duration position) async {
    if (_queue.isEmpty) return;
    var offset = Duration.zero;
    for (final file in _queue) {
      if (offset >= position) break;
      final known = _queueDurations[file];
      if (known != null) {
        offset += known;
        continue;
      }
      if (!isRemoteAudioPath(resolveAudioUrl(file)) && !_remotePackInUse) {
        continue;
      }
      Duration? duration;
      try {
        duration = await _durationOf(file);
      } catch (error) {
        // Один битый файл не должен ронять всю перемотку.
        AppLogger.warning(
          '[AudioPlayerService] длительность $file не измерена: $error',
        );
        continue;
      }
      if (duration == null || duration <= Duration.zero) continue;
      if (!_queue.contains(file)) continue;
      _recordMeasuredDuration(file, duration);
      offset += _queueDurations[file] ?? duration;
    }
    _publishDuration();
  }

  /// Длительность файла очереди: из кеша, иначе замер с записью в кеш.
  /// Remote-файлы без известной длительности НЕ скачиваем ради смещения
  /// (как в _prefetchQueueDurations) — null, смещение не растёт.
  Future<Duration?> _measureQueuedDuration(String file) async {
    final cached = _queueDurations[file];
    if (cached != null) return cached;
    if (isRemoteAudioPath(resolveAudioUrl(file)) || _remotePackInUse) {
      return null;
    }
    try {
      final d = await _durationOf(file);
      if (d != null && d > Duration.zero) {
        _recordMeasuredDuration(file, d);
        return d;
      }
    } catch (error) {
      AppLogger.warning(
        '[AudioPlayerService] длительность $file не измерена: $error',
      );
    }
    return null;
  }

  /// Look-ahead на один файл вперёд: следующее предложение будет
  /// скачано (и его длительность закеширована) до того, как текущее
  /// доиграет — без паузы на сеть между предложениями (N3). В prod
  /// _durationOf для remote скачивает файл через packAudioFetcher.
  void _prefetchNextSentence() {
    final next = _queueIndex + 1;
    if (_queue.isEmpty || next >= _queue.length) return;
    final file = _queue[next];
    unawaited(_durationOf(file).then((duration) {
      if (duration != null && duration > Duration.zero && _queue.contains(file)) {
        _recordMeasuredDuration(file, duration);
      }
    }).catchError((Object error) {
      // Look-ahead — оптимизация; сбой не должен ронять зону.
      AppLogger.warning(
        '[AudioPlayerService] look-ahead длительности $file не удался: $error',
      );
    }));
  }

  /// Позиция трека -> файл очереди для возобновления (H1 аудита).
  ///
  /// Ждёт замера длительностей очереди: раньше маппинг читал
  /// `_queueDurations` ДО завершения `_prefetchQueueDurations` и при
  /// ещё неизмеренных файлах уезжал в первое предложение со всей
  /// позицией трека. Remote-файлы без длительности из пака замеряются
  /// лениво, но только до позиции резюме.
  Future<_QueueTarget?> _mapResumeTarget(Duration resumeAt) async {
    await _durationsReady;
    if (_queue.isEmpty) return null;
    await _fillRemoteDurationsUpTo(resumeAt);
    var offset = Duration.zero;
    for (var i = 0; i < _queue.length; i++) {
      final dur = _queueDurations[_queue[i]];
      // Длительность неизвестна — файл не считаем «бесконечным».
      if (dur == null) continue;
      if (resumeAt < offset + dur) {
        return _QueueTarget(file: _queue[i], index: i, offset: offset);
      }
      offset += dur;
    }
    // Позиция за концом известной части трека — вызывающий решает.
    return null;
  }

  /// Позиция трека -> файл очереди и позиция внутри него.
  ///
  /// Возвращает `null`, если трек не посегментный — тогда перемотка
  /// идёт по единственному файлу как есть.
  _QueueTarget? _mapPosition(Duration position) {
    if (_queue.isEmpty) return null;
    var offset = Duration.zero;
    _QueueTarget? lastKnown;
    for (var i = 0; i < _queue.length; i++) {
      final dur = _queueDurations[_queue[i]];
      // Длительность неизвестна — файл НЕ считаем «бесконечным»:
      // пропускаем его в маппинге (смещение по нему неизвестно).
      if (dur == null) continue;
      if (position < offset + dur) {
        return _QueueTarget(file: _queue[i], index: i, offset: offset);
      }
      offset += dur;
      lastKnown = _QueueTarget(file: _queue[i], index: i, offset: offset - dur);
    }
    // Позиция за пределами известной части трека — последний файл
    // с известной длительностью; если не известна ни одна — первый.
    return lastKnown ??
        _QueueTarget(file: _queue.first, index: 0, offset: Duration.zero);
  }

  /// Перемотка внутри очереди предложений (без смены источника,
  /// если файл уже загружен).
  Future<void> _seekWithinQueue(Duration position) async {
    final target = _mapPosition(position);
    if (target == null) {
      await _gateway.seek(position);
      return;
    }
    if (_queueIndex != target.index) {
      _queueIndex = target.index;
      _queueOffset = target.offset;
      _lastFilePosition = Duration.zero;
      _positionSeenForTrack = false;
      // stop() внутри может породить completed/paused — глушим их,
      // иначе _handlePlayerState сдвинет очередь как при доигрывании.
      _advancing = true;
      try {
        // На web just_audio не меняет источник, пока платформа активна.
        await _gateway.stop();
        await _loadAsset(target.file);
      } finally {
        _advancing = false;
      }
      _publishDuration();
    }
    await _gateway.seek(position - target.offset);
  }

  /// Заполняет длительности очереди из пака (M11) — параллельно путям;
  /// null-элементы пропускаются (замерятся лениво на seek).
  /// F4 (аудит 6): подставленные значения помечаются как pack-sourced —
  /// до сверки с фактической замеренной длительностью.
  void _applySentenceDurations(List<Duration?>? sentenceDurations) {
    if (sentenceDurations == null) return;
    for (var i = 0; i < _queue.length && i < sentenceDurations.length; i++) {
      final d = sentenceDurations[i];
      if (d != null && d > Duration.zero) {
        _queueDurations[_queue[i]] = d;
        _packSourcedDurations.add(_queue[i]);
      }
    }
  }

}
