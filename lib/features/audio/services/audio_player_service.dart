import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/services/analytics.dart';
import '../../../core/utils/logger.dart';
import 'audio_gateway.dart';
import 'audio_url.dart';
import 'mp3_duration.dart';


/// Ошибка воспроизведения, которую сервис публикует наружу (H2 аудита
/// audio-слоя): например, не удалось загрузить следующее предложение
/// посегментного трека — UI показывает локализованное сообщение и
/// предлагает повтор.
enum AudioServiceError {
  /// Не удалось загрузить следующее предложение трека.
  nextSentenceLoadFailed,
}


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


/// Сервис голосового гида.
///
/// Один плеер на всё приложение — воспроизведение не
/// прерывается при переходе между экранами. Обладает
/// защитой от повторного запуска одного и того же аудио:
/// повторный запрос файла, который уже звучит, его не
/// перезапускает.
final class AudioPlayerService {

  AudioPlayerService({
    AudioGateway? gateway,
    Future<Duration?> Function(String assetPath)? durationOf,
  }) : _gateway =
           gateway ??
               JustAudioGateway(),
       // S8: длительность и для remote-URL пака (байты из кеша),
       // иначе перемотка трека не находит нужное предложение.
       _durationOf = durationOf ?? audioDurationOf {
    _playerStateSub =
        _gateway.playerStateStream.listen(_onPlayerState);
    _positionSub =
        _gateway.positionStream.listen((position) {
          // Посегментная озвучка: позиция трека = смещение
          // проигранных предложений + позиция внутри текущего.
          // Заодно запоминаем позицию внутри файла — на web
          // just_audio не присылает длительность каждого файла
          // очереди (35-й проход), и по последней позиции перед
          // завершением файл измеряется сам.
          _lastFilePosition =
              position > _lastFilePosition ? position : _lastFilePosition;
          _positionSeenForTrack = true;
          _lastPosition = _queueOffset + position;
          if (!_positionController.isClosed) {
            _positionController.add(_lastPosition);
          }
        });
    // Б12 (замечание Sonnet): длительность републикуется через
    // собственный фильтр — событие публикуется, только если оно
    // относится к ТЕКУЩЕМУ файлу. Раньше «запаздывающее» событие
    // старого файла приписывалось новому — listened_providers
    // отмечал новую точку на чужой длительности.
    //
    // Баг 9: событие длительности НОВОГО файла может прийти раньше
    // возврата setAsset (платформа отдаёт metadata до завершения
    // метода) — `_assetFile` ещё старый, и фильтр гасил событие.
    // `_pendingAsset` помечает «ожидаемый» ассет на время загрузки.
    _durationSub = _gateway.durationStream.listen((duration) {
      // `_currentFile != null` обязателен: после stop() оба поля
      // null, и `null == null` пропускало бы чужое событие (P2).
      // Посегментная озвучка: играющий файл — элемент очереди, а не
      // логический currentFile, поэтому сверяемся именно с ним.
      final playing = _queue.isNotEmpty && _queueIndex < _queue.length
          ? _queue[_queueIndex]
          : null;
      // Источник события: файл, который грузится/загружен. Событие
      // чужого (предыдущего) файла в очередь не пишем.
      final source = _pendingAsset ?? _assetFile;
      // Во время перехода между файлами очереди событие не
      // атрибутируется никому: длительность нового файла замерит
      // prefetch/перемотка/завершение.
      final relevant = !_advancing &&
          (playing != null
              ? source == playing
              : (_currentFile != null && source == _currentFile));
      if (relevant) {
        if (playing != null && duration != null) {
          _recordMeasuredDuration(playing, duration);
          _publishDuration();
        } else {
          // Единый файл: длительность как есть.
          _lastTotalDuration = duration;
          if (!_durationController.isClosed) {
            _durationController.add(duration);
          }
        }
      }
    });
  }


  final AudioGateway _gateway;

  /// Длительность файла по байтам (кеш внутри mp3_duration).
  /// Инъекция — для тестов: rootBundle и сеть в них недоступны.
  final Future<Duration?> Function(String assetPath) _durationOf;


  /// Очередь файлов-предложений текущего трека (посегментная
  /// озвучка): единый mp3 для плеера больше не единственный
  /// источник — точка звучит набором NNN.mp3 подряд.
  List<String> _queue = const [];

  /// Индекс играемого файла в [_queue].
  int _queueIndex = 0;

  /// Идёт переход к следующему предложению (stop → setAsset →
  /// play): на web pause() внутри stop() присылает повторное
  /// `completed` уже для НОВОГО индекса очереди — без флага такой
  /// эхо-тик двигал очередь ещё раз и файлы шли через один
  /// (001, 003, 005…).
  bool _advancing = false;

  /// Сумма длительностей уже проигранных файлов очереди: к ней
  /// прибавляется позиция внутри текущего файла — UI видит позицию
  /// по всему треку, а не по одному предложению.
  Duration _queueOffset = Duration.zero;

  /// Длительности файлов очереди (заполняются по событиям
  /// durationStream) — нужны для суммарной длительности и seek.
  final Map<String, Duration> _queueDurations = {};

  /// F4 (аудит 6): файлы очереди, чья длительность взята из манифеста
  /// пака (M11) и ещё не сверена с фактической. При расхождении сверх
  /// допуска берём замеренную и (до первого события позиции) перелатчиваем
  /// total — иначе шкала и seek уезжают на устаревших данных пака.
  final Set<String> _packSourcedDurations = {};

  /// F4: по текущему треку уже было событие позиции — после него total
  /// не перелатчивается (N-F17: шкала не прыгает посреди трека).
  bool _positionSeenForTrack = false;

  /// Последняя позиция внутри текущего файла очереди — ею измеряется
  /// длительность завершившегося файла, когда платформа не отдала
  /// durationStream (web, 35-й проход).
  Duration _lastFilePosition = Duration.zero;

  final _positionController = StreamController<Duration>.broadcast();

  /// Последняя опубликованная длительность трека (для реплея).
  Duration? _lastTotalDuration;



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

  /// Поток текущего файла (последний отданный гейтвею ассет).
  ///
  /// Broadcast с реплеем: новый подписчик сразу получает
  /// актуальное значение. Нужен, чтобы виджеты плеера не
  /// показывали состояние чужого файла.
  final _currentFileController =
      StreamController<String?>.broadcast();

  /// Длительность, ПРИВЯЗАННАЯ к текущему файлу (Б12): события
  /// гейтвея относятся к ассету в плеере; публикация идёт только
  /// при совпадении с логическим текущим файлом.
  final _durationController =
      StreamController<Duration?>.broadcast();


  /// Позиции файлов на момент ухода с них — чтобы вернуться
  /// к прерванному треку с того же места.
  final Map<String, Duration> _positions = {};

  static const _maxCachedPositions = 20;


  StreamSubscription<PlayerState>? _playerStateSub;

  StreamSubscription<Duration>? _positionSub;

  StreamSubscription<Duration?>? _durationSub;

  /// Флаг полного уничтожения сервиса (пункт 10): после него
  /// setSpeed и другие публичные вызовы не обращаются к диспознутым
  /// объектам.
  bool _disposed = false;

  /// Файл, фактически загруженный в гейтвей последним успешным
  /// setAsset (Б12): им фильтруются события длительности.
  String? _assetFile;

  /// Файл, который грузится в гейтвей ПРЯМО СЕЙЧАС (баг 9,
  /// замечания Sonnet): помечается ДО setAsset — событие
  /// длительности нового файла приходит раньше возврата метода,
  /// когда `_assetFile` ещё указывает на прежний файл.
  String? _pendingAsset;


  /// Хвост очереди операций: все публичные методы сериализуются,
  /// чтобы конкурентные prepare()/play()/stop() не перемежались.
  Future<void> _op = Future.value();


  String? _currentFile;

  Duration _lastPosition = Duration.zero;

  /// Последнее состояние плеера (processingState).
  ///
  /// just_audio на web не сбрасывает `playing` при естественном
  /// завершении трека — после `completed` он продолжает числиться
  /// играющим, из-за чего кнопка «горит», а повторный play того же
  /// файла молча игнорируется. По этому флагу отличаем
  /// «дослушан до конца» от «реально играет».
  ProcessingState _lastProcessingState = ProcessingState.idle;


  /// Файл, загруженный в плеер (путь к ассету).
  String? get currentFile =>
      _currentFile;


  /// Поток смены загруженного файла (с реплеем текущего).
  Stream<String?> get currentFileStream =>
      Stream.multi((controller) {
        controller.add(_currentFile);
        final sub = _currentFileController.stream.listen(
          controller.add,
          onError: controller.addError,
          onDone: () {
            if (!controller.isClosed) {
              controller.close();
            }
          },
        );
        controller.onCancel = sub.cancel;
      });


  /// Идёт ли сейчас скачка удалённого аудио языкового пакета
  /// (UI: «Загрузка аудио…», S4).
  ValueListenable<bool> get remoteFetchListenable =>
      _gateway.remoteFetchListenable;


  /// Звучит ли сейчас аудио (любой файл).
  ///
  /// Во время перехода к следующему предложению отдаёт последнее
  /// опубликованное значение: синхронное чтение (виджет плеера,
  /// созданный посреди очереди) не должно видеть паузу.
  bool get isPlaying =>
      _advancing ? (_publishedState?.playing ?? false) : _gateway.playing;


  /// Дослушан ли загруженный файл до конца (по последнему событию).
  ///
  /// Нужен виджетам плеера, созданным ПОСЛЕ запуска воспроизведения
  /// (автогид): поток состояния не реплеит прошлые события, поэтому
  /// начальное состояние виджет берёт из сервиса синхронно.
  bool get isCompleted =>
      _lastProcessingState == ProcessingState.completed;


  /// Поток состояния плеера (playing/processingState).
  ///
  /// Отфильтрован: во время смены файла в очереди предложений
  /// события шлюза не публикуются — для UI трек звучит непрерывно,
  /// значок play/pause не мигает (жалоба владельца 13.11.2026).
  Stream<PlayerState> get playerStateStream => _playerStateCtrl.stream;


  /// Текущая позиция воспроизведения.
  ///
  /// Для посегментной озвучки отдаёт позицию по ВСЕМУ треку:
  /// смещение проигранных предложений плюс позиция внутри текущего.
  Stream<Duration> get positionStream =>
      Stream.multi((controller) {
        final sub = _positionController.stream.listen(
          controller.add,
        );
        controller.onCancel = sub.cancel;
      });


  /// Длительность загруженного аудио (null, пока неизвестна).
  ///
  /// Б12: поток отфильтрован — событие гарантированно относится
  /// к [currentFile] (смена файла публикует null, события чужих
  /// ассетов гасятся).
  Stream<Duration?> get durationStream =>
      _durationController.stream;

  /// Последняя опубликованная длительность трека (синхронный доступ).
  ///
  /// N9-A1: broadcast-стрим не реплеит значение, поэтому карточка,
  /// созданная посреди трека (шторка «Сейчас играет»), читает total
  /// отсюда при инициализации.
  Duration? get lastTotalDuration => _lastTotalDuration;

  /// Текущая скорость воспроизведения (P1-6: цикл 0.75/1/1.25/1.5).
  /// Notifier, а не стрим: значение меняется редко, а чип в
  /// карточке плеера слушает его через ValueListenableBuilder.
  final ValueNotifier<double> _speedNotifier = ValueNotifier(1.0);

  ValueListenable<double> get speedListenable => _speedNotifier;

  double get speed => _speedNotifier.value;


  /// Громкость воспроизведения (0..1) — множитель поверх
  /// системной громкости потока мультимедиа.
  final ValueNotifier<double> _volumeNotifier = ValueNotifier(1.0);

  ValueListenable<double> get volumeListenable => _volumeNotifier;

  double get volume => _volumeNotifier.value;

  /// Устанавливает скорость воспроизведения. Работает на лету,
  /// без очереди операций: setSpeed не конфликтует с загрузкой
  /// файлов и перемоткой. После dispose() — тихий no-op (пункт 10
  /// замечаний Sonnet): Notifier диспозится в конце очереди,
  /// вызов из осиротевшего виджета не должен бросать.
  Future<void> setSpeed(double value) async {
    if (_disposed) return;

    final clamped = value.clamp(0.5, 2.0);

    if (clamped == _speedNotifier.value) return;

    _speedNotifier.value = clamped;

    try {
      await _gateway.setSpeed(clamped);
    } catch (error) {
      AppLogger.error(
        '[AudioPlayerService] setSpeed error',
        error: error,
      );
    }
  }


  /// Устанавливает громкость плеера (0..1). Работает на лету,
  /// без очереди операций: как и setSpeed, не конфликтует с
  /// загрузкой файлов. После dispose() — тихий no-op.
  Future<void> setVolume(double value) async {
    if (_disposed) return;

    final clamped = value.clamp(0.0, 1.0);

    if (clamped == _volumeNotifier.value) return;

    _volumeNotifier.value = clamped;

    try {
      await _gateway.setVolume(clamped);
    } catch (error) {
      AppLogger.error(
        '[AudioPlayerService] setVolume error',
        error: error,
      );
    }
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


  /// Prefetch длительностей очереди завершён (локальные файлы замерены,
  /// remote без данных пака замеряются лениво дальше).
  bool _queueDurationsPrefetched = false;


  /// Зафиксированная длительность текущего трека (N-F17): первое
  /// опубликованное непустое значение не меняется до смены трека.
  Duration? _latchedTotal;


  /// Точная длительность трека (audioMs точки), если известна:
  /// сумма длительностей предложений становится известной только
  /// по мере проигрывания, а UI показывает время сразу.
  Duration? _totalOverride;


  /// Готовность длительностей очереди: перемотка ждёт её, иначе
  /// позиция трека не находит нужное предложение.
  Future<void>? _durationsReady;

  /// N9-A2: когда целевая локаль — языковой пак (активен или ещё качается),
  /// bundle mp3 не заиграют (трек уйдёт из audio-store) — их НЕ скачиваем
  /// ради длительностей: на холодном старте en-устройства в окне докачки
  /// пака открытие точки раньше выкачивало весь трек из бандла (~1.7–3 МБ).
  /// Флаг ставит audioPlayerServiceProvider по locale/pendingLocale.
  bool _remotePackInUse = false;

  /// См. [_remotePackInUse].
  void setRemotePackInUse(bool value) {
    _remotePackInUse = value;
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

  /// Поток состояния для UI: повторяет шлюз, но во время перехода к
  /// следующему предложению молчит — иначе значок play/pause мигает
  /// на каждом файле очереди (жалоба владельца 13.11.2026).
  final _playerStateCtrl = StreamController<PlayerState>.broadcast(sync: true);

  /// Поток ошибок воспроизведения для UI (H2 аудита): тихий отказ
  /// загрузки следующего предложения больше не молчит — снекбар с
  /// локализованным текстом и действием «Повторить».
  final _errorController = StreamController<AudioServiceError>.broadcast();

  /// Ошибки воспроизведения, о которых сервис сообщает наружу.
  Stream<AudioServiceError> get errorStream => _errorController.stream;

  void _publishError(AudioServiceError error) {
    if (!_errorController.isClosed) {
      _errorController.add(error);
    }
  }

  /// Последнее отданное UI состояние (дедуп + синхронные чтения).
  PlayerState? _publishedState;

  /// Публикует состояние UI, если оно изменилось.
  /// PlayerState не реализует == — сравниваем по полям.
  void _publishPlayerState(PlayerState state) {
    final prev = _publishedState;
    if (prev != null &&
        prev.playing == state.playing &&
        prev.processingState == state.processingState) {
      return;
    }
    _publishedState = state;
    if (!_playerStateCtrl.isClosed) {
      _playerStateCtrl.add(state);
    }
  }

  /// Публикует длительность трека с реплеем последнего значения.
  ///
  /// N-F17: первое непустое значение фиксируется (latch) — total не
  /// «прыгает» при дозамере длительностей файлов очереди.
  void _publishDuration() {
    final computed = _latchedTotal ?? _totalDuration();
    if (computed != null) {
      _latchedTotal = computed;
    }
    _lastTotalDuration = computed;
    if (!_durationController.isClosed) {
      _durationController.add(_lastTotalDuration);
    }
  }


  void _onPlayerState(
    PlayerState state,
  ) {
    _handlePlayerState(state);

    // Переход к следующему предложению для UI невидим: stop() и
    // setAsset сменяют playing/processingState, и значок плеера мигал
    // бы play→pause на каждом файле. Пока идёт переход, держим
    // последнее опубликованное состояние.
    if (!_advancing) {
      _publishPlayerState(state);
    }
  }

  void _handlePlayerState(
    PlayerState state,
  ) {
    _lastProcessingState = state.processingState;

    if (state.processingState == ProcessingState.completed) {
      // Эхо остановки предыдущего файла: пока переключаем источник,
      // любое completed — не завершение текущего предложения.
      if (_advancing) {
        return;
      }
      // Посегментная озвучка: предложение доиграло — переходим
      // к следующему, трек не прерывается.
      if (_queue.isNotEmpty && _queueIndex + 1 < _queue.length) {
        final next = _queueIndex + 1;
        final played = _queue[_queueIndex];
        // Длительность доигранного файла: точная из durationStream,
        // иначе — последняя позиция внутри него. На web just_audio
        // молчит о длительностях файлов очереди (35-й проход), и без
        // замера смещение трека не росло — прогресс «откатывался» на
        // каждом предложении. Смещение фиксируется в _playQueueIndex
        // (и при успехе, и при сбое следующего файла) — ровно один раз.
        final dur = _queueDurations[played] ?? _lastFilePosition;
        _advancing = true;
        _enqueue(() => _playQueueIndex(next, playedDuration: dur));
        return;
      }
      // Очередь кончилась (или её нет) — как раньше: позиция
      // прослушанного трека сбрасывается.
      _lastFilePosition = Duration.zero;

      final file = _currentFile;

      if (file != null) {
        _positions.remove(file);
      }
    }
  }


  /// Загружает и воспроизводит файл очереди [index] (переход к
  /// следующему предложению).
  ///
  /// Ошибка загрузки уходит в [errorStream] (H2 аудита): раньше она была
  /// только в логе, UI получал «доиграл до конца», а трек молча
  /// останавливался. Состояние очереди при сбое консистентно: индекс
  /// уже указывает на неудавшийся файл — его можно повторить
  /// ([retryCurrentSentence]) или пропустить ([skipCurrentSentence]).
  Future<void> _playQueueIndex(int index, {Duration? playedDuration}) async {
    if (index >= _queue.length) {
      // Очередь сменилась, пока переход ждал своей очереди — нечего играть.
      _advancing = false;
      return;
    }
    // Смещение за ПРОИГРАННЫЙ файл и индекс нового фиксируем ДО загрузки:
    // look-ahead и обработчики событий видят актуальный индекс.
    // Ровно один раз на переход — retry/skip длительность не добавляют.
    if (playedDuration != null) {
      var effective = playedDuration;
      // Длительность проигранного файла неизвестна и он не играл —
      // смещение не росло бы; дожидаемся замера (как в _fillRemoteDurationsUpTo).
      if (effective <= Duration.zero && index > 0 && index <= _queue.length) {
        effective = await _measureQueuedDuration(_queue[index - 1]) ??
            Duration.zero;
      }
      _queueOffset += effective;
      _queueIndex = index;
      _lastFilePosition = Duration.zero;
    }
    try {
      // Web: just_audio НЕ переключает источник, пока платформа
      // активна (элемент играет) — setAudioSource молча
      // возвращает длительность ПРЕЖНЕГО файла, src не
      // переприсваивается, и звучит то же предложение по кругу.
      // stop() освобождает платформу — тот же приём, что в
      // playSentences перед первым setAsset.
      await _gateway.stop();
      await _loadAsset(_queue[index]);
      await _gateway.play();
      // N3: look-ahead на одно предложение вперёд.
      _prefetchNextSentence();
    } catch (error) {
      AppLogger.error(
        '[AudioPlayerService] не удалось играть следующее предложение',
        error: error,
      );
      _publishError(AudioServiceError.nextSentenceLoadFailed);
    } finally {
      // Флаг снимается и при ошибке: иначе следующее offered
      // completed осталось бы без обработки навсегда.
      _advancing = false;
      // Фактическое состояние после перехода — в UI: играет
      // (или упало), но уже без мигания промежуточных шагов.
      // completed от ПРЕДЫДУЩЕГО файла не публикуем как состояние
      // нового — иначе UI видит «завершён» у только что начатого трека.
      // Фактическое состояние плеера шлюз синхронно не отдаёт, поэтому
      // устаревшее completed заменяем на idle, а не на ready.
      final processing = _lastProcessingState == ProcessingState.completed
          ? ProcessingState.idle
          : _lastProcessingState;
      _publishPlayerState(
        PlayerState(_gateway.playing, processing),
      );
    }
  }


  /// Повторяет загрузку текущего предложения очереди после сбоя (H2) —
  /// действие снекбара «Повторить».
  Future<void> retryCurrentSentence() async {
    if (_disposed) return;
    await _enqueue(() async {
      if (_queue.isEmpty || _queueIndex >= _queue.length) return;
      _advancing = true;
      await _playQueueIndex(_queueIndex);
    });
  }


  /// Пропускает неудавшееся предложение и пробует следующее (H2) —
  /// «продолжить со следующего предложения» после отказа загрузки.
  Future<void> skipCurrentSentence() async {
    if (_disposed) return;
    await _enqueue(() async {
      if (_queue.isEmpty || _queueIndex + 1 >= _queue.length) return;
      final skipped = _queue[_queueIndex];
      final skippedDuration = _queueDurations[skipped] ??
          await _measureQueuedDuration(skipped) ??
          _lastFilePosition;
      _queueOffset += skippedDuration;
      _queueIndex++;
      _lastFilePosition = Duration.zero;
      _advancing = true;
      await _playQueueIndex(_queueIndex);
    });
  }


  void _setCurrent(
    String? file,
  ) {

    final changed = _currentFile != file;

    _currentFile = file;

    // Позиция относится к ПРЕДЫДУЩЕМУ файлу: у нового она появится
    // только с первым событием positionStream. Без сброса уход с
    // нового файла (до его первого события) кешировал бы в него
    // позицию старого.
    _lastPosition = Duration.zero;
    _lastFilePosition = Duration.zero;

    // Б12: длительность предыдущего файла больше не его —
    // потребители сбрасываются до события нового файла.
    if (changed && !_durationController.isClosed) {
      _durationController.add(null);
    }

    if (!_currentFileController.isClosed) {

      _currentFileController.add(file);
    }
  }


  /// Выстраивает операцию в очередь за предыдущими.
  Future<void> _enqueue(
    Future<void> Function() action,
  ) {

    final result = _op.then((_) => action());

    // Ошибка конкретной операции не «рвёт» очередь.
    _op = result.then((_) {}, onError: (_) {});

    return result;
  }


  /// Запоминает позицию текущего файла перед уходом с него.
  Future<void> _cacheCurrentPosition() async {

    final file = _currentFile;

    if (file == null) {

      return;
    }

    if (_lastPosition <= Duration.zero) {

      return;
    }

    // Настоящий LRU: remove+insert перемещает ключ в конец.
    // Простой `_positions[file] = …` оставлял ключ на старом
    // месте, и «недавно прослушанный» трек вытеснялся первым.
    _positions.remove(file);

    _positions[file] = _lastPosition;

    if (_positions.length > _maxCachedPositions) {

      final oldest = _positions.keys.first;

      _positions.remove(oldest);
    }
  }


  /// Восстанавливает состояние после неудачной загрузки файла:
  /// возвращает прежний файл в плеер, чтобы потеря не была
  /// безвозвратной.
  Future<void> _restoreAfterError(
    String? previous,
    Object error,
    String operation,
    String filePath,
  ) async {

    AppLogger.error(
      '[AudioPlayerService] $operation failed for $filePath',
      error: error,
    );

    _setCurrent(previous);

    if (previous == null) {

      // Восстанавливать нечего — очередь не должна висеть на мёртвом треке.
      _resetQueueState();

      return;
    }

    try {

      await _gateway.stop();

      await _loadAsset(previous);

    } catch (_) {

      _setCurrent(null);

      _resetQueueState();
    }
  }


  /// Загружает ассет в гейтвей с пометкой «ожидаемого» (баг 9):
  /// события длительности, приходящие ВО ВРЕМЯ setAsset,
  /// относятся к этому файлу и не гасятся фильтром.
  Future<void> _loadAsset(String filePath) async {
    _pendingAsset = filePath;

    try {
      await _gateway.setAsset(filePath);

      _assetFile = filePath;
    } finally {
      _pendingAsset = null;
    }
  }


  /// Предзагружает файл, не начиная воспроизведение.
  ///
  /// Нужно, чтобы при открытии плеера сразу стала известна
  /// длительность файла (иначе до нажатия Play показывается
  /// «00:00»). Плеер глобальный, поэтому загрузка нового файла
  /// останавливает прежний. Чтобы не обрывать звучащий трек
  /// (например, при открытии шита другого POI во время
  /// прослушивания), файл грузится, только если сейчас ничего
  /// не играет; длительность в любом случае известна из байтов
  /// MP3, а реальная загрузка происходит по нажатию Play.
  Future<void> prepare(
    String filePath,
  ) async {

    if (_disposed) return;

    AppLogger.info(
      '[AudioPlayerService] prepare $filePath '
      'current=$_currentFile playing=${_gateway.playing}',
    );

    await _enqueue(() async {

      if (_currentFile == filePath) {

        return;
      }

      _resetQueueState();

      // Дослушанный до конца трек на web всё ещё числится
      // играющим — предзагрузку это не должно останавливать.
      final completed =
          _lastProcessingState == ProcessingState.completed;

      if (_gateway.playing && !completed) {

        AppLogger.info(
          '[AudioPlayerService] prepare $filePath '
          'skip (another file is playing)',
        );

        return;
      }

      final previous = _currentFile;

      try {

        await _cacheCurrentPosition();

        _setCurrent(filePath);

        await _gateway.stop();

        await _loadAsset(filePath);

      } catch (error) {

        await _restoreAfterError(
          previous,
          error,
          'prepare',
          filePath,
        );
      }
    });
  }


  /// Воспроизводит файл.
  ///
  /// Если файл уже звучит — ничего не делает (защита от
  /// повторного запуска). Если звучит другой файл — он
  /// заменяется новым. Файл с сохранённой позицией
  /// возобновляется с неё (один раз), прерванный трек можно
  /// дослушать.
  Future<void> play(
    String filePath,
  ) async {

    if (_disposed) return;

    AppLogger.info(
      '[AudioPlayerService] play $filePath '
      'current=$_currentFile playing=${_gateway.playing}',
    );

    await _enqueue(() => _playInternal(filePath));
  }


  Future<void> _playInternal(
    String filePath,
  ) async {

    // Дослушанный до конца файл — не «играющий»: повторный play
    // должен перезапустить его с начала, а не игнорироваться.
    final completed =
        _lastProcessingState == ProcessingState.completed;

    if (_currentFile == filePath &&
        _gateway.playing &&
        !completed) {

      AppLogger.info('[AudioPlayerService] skip (same file playing)');

      return;
    }

    if (_currentFile == filePath && completed) {

      // Дослушанный до конца файл перезапускаем с начала. На web
      // простое seek(0)+play() на том же HTML5-элементе не даёт
      // новых событий воспроизведения — playing/позиция не
      // обновляются, и строчка «замирает» при живом звуке. Поэтому
      // источник пересоздаём полностью, как при смене файла:
      // stop() сбрасывает плеер, setAsset() грузит файл заново.
      try {

        if (_queue.isNotEmpty) {
          // Посегментный трек: логический путь не существует как
          // ассет — перезапускаем с первого предложения, очередь
          // и замеренные длительности сохраняем.
          _queueIndex = 0;
          _queueOffset = Duration.zero;
          _lastFilePosition = Duration.zero;
          _positionSeenForTrack = false;
          _latchedTotal = null;
          _advancing = false;

          await _gateway.stop();

          await _loadAsset(_queue.first);
        } else {
          await _gateway.stop();

          await _loadAsset(filePath);
        }

        // Трек перезапускается с начала: прежняя позиция (у конца
        // файла) больше не его позиция — не кешировать её при
        // паузе до первого события positionStream.
        _lastPosition = Duration.zero;

      } catch (error) {

        AppLogger.error(
          'Не удалось перезапустить завершённый трек',
          error: error,
        );

        rethrow;
      }
    }

    if (_currentFile != filePath) {

      // Переход на другой трек: очередь прежнего не нужна.
      _resetQueueState();

      final previous = _currentFile;

      try {

        await _cacheCurrentPosition();

        _setCurrent(filePath);

        // На web just_audio не переключает источник, пока звучит
        // предыдущий файл (старый аудиоэлемент продолжает играть).
        // stop() сбрасывает плеер в idle, после чего setAsset
        // грузит нужный файл с чистого элемента.
        await _gateway.stop();

        await _loadAsset(filePath);

        // Возобновляем трек с сохранённой позиции один раз.
        final resumeAt = _positions.remove(filePath);

        if (resumeAt != null && resumeAt > Duration.zero) {

          // Посегментная озвучка: позиция трека -> файл очереди (H1:
          // маппинг ждёт замера длительностей, см. _mapResumeTarget).
          final target = await _mapResumeTarget(resumeAt);
          if (target != null) {
            _queueIndex = target.index;
            _queueOffset = target.offset;
            if (target.index != 0) await _loadAsset(target.file);
            await _gateway.seek(resumeAt - target.offset);
          } else if (_queue.isEmpty) {
            // Одиночный файл: позиция как есть.
            await _gateway.seek(resumeAt);
          } else {
            // Позиция за пределами известной длительности: seek(resumeAt)
            // клампился бы в конец файла и давал ложный completed —
            // начинаем с начала.
            await _gateway.seek(Duration.zero);
          }
        }

      } catch (error) {

        await _restoreAfterError(
          previous,
          error,
          'play',
          filePath,
        );

        rethrow;
      }
    }

    try {

      await _gateway.play();

    } catch (error) {

      AppLogger.error(
        'Не удалось воспроизвести аудио $filePath',
        error: error,
      );

      rethrow;
    }
  }


  Future<void> pause() async {

    if (_disposed) return;

    AppLogger.info('[AudioPlayerService] pause');

    await _enqueue(() async {

      try {

        await _gateway.pause();

      } catch (error) {

        AppLogger.error(
          'Не удалось поставить аудио на паузу',
          error: error,
        );
      }
    });
  }


  /// Полный сброс: источник очищается, позиция файла — тоже
  /// (следующее прослушивание начнётся с начала).
  Future<void> stop() async {

    if (_disposed) return;

    AppLogger.info('[AudioPlayerService] stop');

    await _enqueue(() async {

      final file = _currentFile;

      _setCurrent(null);

      // Очередь предложений трека очищается вместе с остановкой.
      _resetQueueState();

      if (file != null) {

        _positions.remove(file);
      }

      try {

        await _gateway.stop();

        _assetFile = null;

      } catch (error) {

        AppLogger.error(
          'Не удалось остановить аудио',
          error: error,
        );
      }
    });
  }


  Future<void> seek(
    Duration position,
  ) async {

    if (_disposed) return;

    AppLogger.info(
      '[AudioPlayerService] seek ${position.inMilliseconds} ms',
    );

    await _enqueue(() async {

      try {

        // Без длительностей очереди перемотка слепая: позиция трека
        // уходила в первое предложение (жалоба владельца 13.11.2026).
        await _durationsReady;

        // N3: длительности удалённых файлов замеряем лениво, только
        // до целевой позиции (скачиваем не весь трек, а нужные файлы).
        await _fillRemoteDurationsUpTo(position);

        await _seekWithinQueue(position);

      } catch (error) {

        AppLogger.error(
          'Не удалось перемотать аудио',
          error: error,
        );
        // M6 аудита: ошибка обязана дойти до UI — иначе оптимистичная
        // позиция после seek не откатывается и цифра врёт.
        rethrow;
      }
    });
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


  /// Перемотка и старт воспроизведения с этого места.
  ///
  /// Жест пользователя: «нажал на дорожку — слушаю отсюда». Отдельный
  /// метод, а не seek + play: play() тянет позицию из кеша трека, а
  /// здесь позиция задана явно.
  Future<void> seekAndPlay(
    Duration position,
  ) async {

    if (_disposed) return;

    AppLogger.info(
      '[AudioPlayerService] seekAndPlay ${position.inMilliseconds} ms',
    );

    await _enqueue(() async {

      try {

        await _durationsReady;

        // N3: ленивая замерка длительностей remote-файлов до позиции seek.
        await _fillRemoteDurationsUpTo(position);

        final target = _mapPosition(position);

        // Дослушанный до конца трек: источник мёртв, на web play()
        // без пересоздания не даёт событий — пересоздаём как при
        // завершении (A8).
        final completed =
            _lastProcessingState == ProcessingState.completed;

        if (target == null && _currentFile == null) {
          // Нечего перематывать: трека нет (например, после stop()).
          AppLogger.warning('[AudioPlayerService] seekAndPlay: нет текущего файла');
          return;
        }

        final needLoad = target == null
            ? completed && _currentFile != null
            : completed || target.file != (_assetFile ?? '');

        // Флаг поднимаем ДО stop(): эхо completed от остановки не
        // должно сдвигать очередь (как при обычном переходе).
        if (needLoad) {
          _advancing = true;
        }

        try {
          if (needLoad) {
            await _gateway.stop();
            await _loadAsset(target?.file ?? _currentFile!);
            if (target != null && !completed) {
              // Файл сменился — смещение к нему уже посчитано.
              if (_queueIndex != target.index) {
                _queueIndex = target.index;
                _queueOffset = target.offset;
                _lastFilePosition = Duration.zero;
              }
            }
          }

          await _gateway.seek(
            target == null ? position : position - target.offset,
          );

          await _gateway.play();
        } finally {
          if (needLoad) {
            _advancing = false;
            // completed от прежнего файла не публикуем как состояние
            // нового источника (фактическое состояние шлюз синхронно
            // не отдаёт — публикуем idle вместо устаревшего completed).
            final processing =
                _lastProcessingState == ProcessingState.completed
                    ? ProcessingState.idle
                    : _lastProcessingState;
            _publishPlayerState(
              PlayerState(_gateway.playing, processing),
            );
          }
        }

      } catch (error) {

        AppLogger.error(
          'Не удалось перемотать и играть аудио',
          error: error,
        );
        // M6 аудита: UI откатывает оптимистичную позицию по этому
        // исключению (audio_guide_player._performSeek).
        rethrow;
      }
    });
  }


  /// Играет точку набором файлов-предложений подряд.
  ///
  /// Посегментная озвучка: [paths] — `NNN.mp3` из папки точки,
  /// [logicalFile] — единый путь (`Poi.audioAssetPath`), который
  /// виджеты сравнивают с `currentFile`. [totalDuration] — точная
  /// длительность трека (audioMs точки), если известна.
  /// [sentenceDurations] — длительности файлов из языкового пакета
  /// (M11), параллельно [paths]; null-элементы замеряются лениво.
  Future<void> playSentences(
    List<String> paths,
    String logicalFile, {
    Duration? totalDuration,
    List<Duration?>? sentenceDurations,
  }) async {

    if (paths.isEmpty || _disposed) return;

    AppLogger.info(
      '[AudioPlayerService] playSentences $logicalFile '
      '(${paths.length} предложений)',
    );

    await _enqueue(() async {

      final completed =
          _lastProcessingState == ProcessingState.completed;

      if (_currentFile == logicalFile &&
          _gateway.playing &&
          !completed) {
        return; // тот же трек уже звучит
      }

      final previous = _currentFile;

      try {
        await _cacheCurrentPosition();
        _setCurrent(logicalFile);
        // Очередь прежнего трека снимается ДО stop(): на web pause()
        // внутри stop() присылает повторное completed, и на чужой
        // очереди он сдвинул бы уже не играющий трек.
        _resetQueueState();
        await _gateway.stop();

        _queue = List.unmodifiable(paths);
        _totalOverride = totalDuration;
        _applySentenceDurations(sentenceDurations);

        _publishDuration();
        // Длительности очереди — заранее: без них перемотка по
        // треку слепая (см. _prefetchQueueDurations). Удалённые файлы
        // пака при этом НЕ скачиваются (N3).
        _durationsReady = _prefetchQueueDurations();

        await _loadAsset(_queue.first);

        final resumeAt = _positions.remove(logicalFile);

        if (resumeAt != null && resumeAt > Duration.zero) {
          // Возобновление трека: позиция трека -> файл очереди (H1:
          // маппинг ждёт замера длительностей, см. _mapResumeTarget).
          final target = await _mapResumeTarget(resumeAt);
          if (target != null) {
            _queueIndex = target.index;
            _queueOffset = target.offset;
            if (target.index != 0) await _loadAsset(target.file);
            await _gateway.seek(resumeAt - target.offset);
          } else if (_queue.isEmpty) {
            // Одиночный файл: позиция как есть.
            await _gateway.seek(resumeAt);
          } else {
            // Позиция за пределами известной длительности: seek(resumeAt)
            // клампился бы в конец файла и давал ложный completed —
            // начинаем с начала.
            await _gateway.seek(Duration.zero);
          }
        }

        await _gateway.play();
      } catch (error) {
        _resetQueueState();
        await _restoreAfterError(previous, error, 'playSentences', logicalFile);
      }
    });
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


  /// Играет трек точки: набором файлов-предложений (посегментная
  /// озвучка), иначе — единым файлом, как раньше.
  ///
  /// UI зовёт этот метод вместо [play] с тем же путём
  /// (`Poi.audioAssetPath`); пути предложений приходят из poi.json.
  Future<void> playTrack(
    String filePath, {
    List<String> sentencePaths = const [],
    Duration? totalDuration,
    List<Duration?>? sentenceDurations,
  }) async {
    // Аналитика (TASK E4): старт трека. Путь — логический id, не URL.
    Analytics.track('audio_play', {'track': filePath.split('/').take(4).join('/')});
    if (sentencePaths.isEmpty) {
      await play(filePath);
      return;
    }

    await playSentences(
      sentencePaths,
      filePath,
      totalDuration: totalDuration,
      sentenceDurations: sentenceDurations,
    );
  }


  /// Предзагружает трек точки (набор предложений или единый файл).
  Future<void> prepareTrack(
    String filePath, {
    List<String> sentencePaths = const [],
    Duration? totalDuration,
    List<Duration?>? sentenceDurations,
  }) async {
    if (sentencePaths.isEmpty) {
      await prepare(filePath);
      return;
    }

    await prepareSentences(
      sentencePaths,
      filePath,
      totalDuration: totalDuration,
      sentenceDurations: sentenceDurations,
    );
  }


  /// Предзагружает первое предложение трека (длительность трека
  /// берётся из [totalDuration], а не из одного файла).
  Future<void> prepareSentences(
    List<String> paths,
    String logicalFile, {
    Duration? totalDuration,
    List<Duration?>? sentenceDurations,
  }) async {

    if (paths.isEmpty || _disposed) return;

    await _enqueue(() async {

      if (_currentFile == logicalFile) return;

      final completed =
          _lastProcessingState == ProcessingState.completed;

      if (_gateway.playing && !completed) return;

      final previous = _currentFile;

      try {
        await _cacheCurrentPosition();
        _setCurrent(logicalFile);
        // Как в playSentences: чужую очередь снимаем до stop(), пока
        // эхо-stop не сдвинуло не играющий трек.
        _resetQueueState();
        await _gateway.stop();

        _queue = List.unmodifiable(paths);
        _totalOverride = totalDuration;
        _applySentenceDurations(sentenceDurations);
        _durationsReady = _prefetchQueueDurations();

        await _loadAsset(_queue.first);
      } catch (error) {
        _resetQueueState();
        await _restoreAfterError(previous, error, 'prepareSentences', logicalFile);
      }
    });
  }


  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    await _enqueue(() async {

      await _playerStateSub?.cancel();

      await _positionSub?.cancel();

      await _durationSub?.cancel();
      await _playerStateCtrl.close();
      await _errorController.close();

      try {

        await _gateway.stop();

      } catch (_) {

        // Игнорируем: плеер и так уничтожается.
      }

      await _gateway.dispose();

      await _currentFileController.close();

      await _durationController.close();

      await _positionController.close();

      // Notifier диспозится ПОСЛЕ завершения очереди: отложенные
      // операции не читают диспознутый объект (пункт 10).
      _speedNotifier.dispose();
      _volumeNotifier.dispose();
    });
  }
}
