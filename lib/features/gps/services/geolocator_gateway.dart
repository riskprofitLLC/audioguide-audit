import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/utils/logger.dart';
import '../models/user_position.dart';
import 'location_gateway.dart';

/// Реализация [LocationGateway] на платформенном пакете geolocator.
///
/// Работает на Android, iOS и web (браузерная геолокация).
class GeolocatorGateway implements LocationGateway {

  /// Конструктор.
  ///
  /// [isWeb] и [secureContext] — параметры ради тестов web-ветки:
  /// в тестовой среде `kIsWeb` всегда false, а `Uri.base` — file://.
  GeolocatorGateway({
    bool? isWeb,
    bool? secureContext,
  })  : _isWeb = isWeb ?? kIsWeb,
        _secureContextOverride = secureContext;

  /// Работаем ли через браузерную геолокацию.
  final bool _isWeb;

  /// Переопределение «безопасного контекста» (только тесты).
  final bool? _secureContextOverride;

  /// Таймаут «дешёвых» вызовов: метод-канал geolocator на
  /// отдельных устройствах/эмуляторах мог не отвечать ВООБЩЕ
  /// (проверено на API 36) — без таймаута плашка геолокации
  /// не появлялась, а тапы по ней молчали вечно.
  static const _quickCallTimeout = Duration(seconds: 5);

  /// Таймаут запроса разрешения: системный диалог открыт, пока
  /// пользователь его читает — Future живёт минуты.
  static const _requestTimeout = Duration(seconds: 60);

  /// Таймаут разовой позиции на native (A5, 17-й проход).
  ///
  /// Единая константа шлюза: UI показывает «до 15 с» — спиннер
  /// на кнопке не должен крутиться дольше обещанного. Изменяемая
  /// ради теста таймаута (мок канала не отвечает — иначе тест
  /// ждал бы 15 с реального времени).
  @visibleForTesting
  static Duration nativeLocateTimeout = const Duration(seconds: 15);

  /// Таймаут разовой позиции на web (A5).
  ///
  /// Браузерный дефолт getCurrentPosition — 10 с: явный timeLimit
  /// 20 с перекрывает его, иначе Chrome обрубал запрос ДО нашего
  /// таймаута (17-й проход, 53db091).
  @visibleForTesting
  static Duration webLocateTimeout = const Duration(seconds: 20);

  /// Настройки потока позиций под платформу.
  ///
  /// Вынесено в метод ради теста: настройки влияют на расход
  /// батареи (P8), а geolocator-объекты проверяемы напрямую.
  ///
  /// [isWeb] — параметр ради теста web-ветки (константа `kIsWeb`
  /// в тестах всегда false).
  @visibleForTesting
  static LocationSettings streamSettings({bool isWeb = kIsWeb}) {

    // Web (17-й проход): Chrome на Android отдаёт
    // TargetPlatform.android — без этой ветки на web уходили
    // AndroidSettings, которые geolocator_web не понимает.
    //
    // A14 (17-й проход): timeLimit из настроек потока УДАЛЁН —
    // у стоящего пользователя браузер кидал TIMEOUT, поток
    // умирал, а сервис перезапускал его с растущей паузой.
    // watchPosition без timeLimit просто ждёт свой первый фикс
    // столько, сколько нужно, — это и есть нужное поведение
    // живого потока. Разовая позиция (кнопка GPS) ограничена
    // своим [webLocateTimeout].
    if (isWeb) {
      return WebSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        maximumAge: const Duration(minutes: 1),
      );
    }

    // Android: интервал заменяет «срочные» обновления geolocator —
    // позиции карте/автогиду нужны не чаще пары раз в секунду,
    // а датчик не разряжает батарею максимальной частотой.
    if (defaultTargetPlatform == TargetPlatform.android) {

      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 2),
      );
    }

    // iOS: ActivityType.fitness + автопауза — система сама
    // приостанавливает обновления, когда пользователь стоит
    // на месте, и будит поток при движении.
    if (defaultTargetPlatform == TargetPlatform.iOS) {

      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: true,
      );
    }

    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    );
  }


  /// Настройки разовой позиции (A5): web — medium-точность
  /// (WiFi/вышки, секунды вместо GPS-чипа) + разрешённый кеш;
  /// native — высокая точность GPS.
  ///
  /// [isWeb] — параметр ради теста web-ветки.
  @visibleForTesting
  static LocationSettings locateSettings({bool isWeb = kIsWeb}) {
    if (isWeb) {
      return WebSettings(
        accuracy: LocationAccuracy.medium,
        maximumAge: const Duration(minutes: 2),
        timeLimit: webLocateTimeout,
      );
    }

    // НЕ const: nativeLocateTimeout — мутабельная стот-константа
    // ради теста таймаута.
    return LocationSettings(
      accuracy: LocationAccuracy.high,
      // A8 (18-й проход): платформа отменяет запрос сама — внешний
      // timeout обрывает только Dart-ожидание, нативный опрос GPS
      // продолжал работать в фоне и зря тратил батарею.
      timeLimit: nativeLocateTimeout,
    );
  }

  @override
  Future<LocationPermissionStatus> checkPermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled()
          .timeout(_quickCallTimeout);

      if (!serviceEnabled) {
        return LocationPermissionStatus.serviceOff;
      }

      // Web: небезопасный origin (http по IP, а не localhost/https) —
      // проверка здесь та же, что в [ensurePermission]: иначе
      // Permissions API на http врёт granted/denied, плашка
      // показывает «нет прав», а сервис позиций ретраит поток
      // вечно (браузер отвечает «Only secure origins»).
      if (_isWeb && !_isSecureContext) {

        AppLogger.warning(
          '[GeolocatorGateway] небезопасный origin — геолокация '
          'недоступна',
        );

        return LocationPermissionStatus.insecureContext;
      }

      return _mapPermission(
        await Geolocator.checkPermission().timeout(_quickCallTimeout),
      );
    } catch (error, stack) {
      AppLogger.error(
        'Не удалось проверить разрешение на геолокацию',
        error: error,
        stackTrace: stack,
      );

      // A11 (18-й проход): зависший канал — НЕ «denied»: плашка
      // «Включить геолокацию» у человека с правами врала.
      return LocationPermissionStatus.unknown;
    }
  }

  @override
  Future<LocationPermissionStatus> ensurePermission({
    @visibleForTesting Future<void> Function()? webPositionProbe,
  }) async {

    try {

      final serviceEnabled = await Geolocator.isLocationServiceEnabled()
          .timeout(_quickCallTimeout);

      if (!serviceEnabled) {

        AppLogger.warning('Служба геолокации отключена');

        return LocationPermissionStatus.serviceOff;
      }

      // Web: на небезопасном origin (http по IP, а не localhost)
      // браузер не отдаёт геолокацию вообще — честнее сказать это,
      // чем «разрешите в настройках» (Permissions API там ещё и
      // врёт denied/deniedForever).
      if (_isWeb && !_isSecureContext) {

        AppLogger.warning(
          '[GeolocatorGateway] небезопасный origin — геолокация '
          'недоступна',
        );

        return LocationPermissionStatus.insecureContext;
      }

      // Проверка разрешения может БРОСИТЬ (Safari/iOS 16: TypeError
      // из navigator.permissions.query) — это не «не смогли
      // проверить», а повод спросить настоящий геолокатор.
      LocationPermission? permission;

      try {

        permission =
            await Geolocator.checkPermission().timeout(_quickCallTimeout);

      } catch (error) {

        AppLogger.warning(
          '[GeolocatorGateway] checkPermission недоступен: '
          '${error.runtimeType} — спрашиваем напрямую',
        );

        permission = null;
      }

      // A9 (17-й проход): unableToDetermine — web-браузеры без
      // Permission API — раньше переводился в denied БЕЗ запроса:
      // человек видел подсказку, хотя диалог ему не показывали.
      //
      // Web-фикс: Permissions API в WebKit отдаёт prompt/denied
      // при ВЫДАННОМ разрешении (WebKit bugs 275479/275950/289664)
      // — на web спрашиваем геолокатор всегда, кроме явного
      // granted; только он и есть источник правды.
      if (needsPermissionRequest(permission, isWeb: _isWeb)) {

        // Web: спрашиваем НАСТОЯЩИМ геолокатором, а не
        // Geolocator.requestPermission() — тот внутри зовёт
        // getCurrentPosition без настроек и на ЛЮБУЮ ошибку отдаёт
        // deniedForever: таймаут и «позиция недоступна» выглядели
        // как «браузер запретил навсегда», и пользователь уходил
        // в настройки без причины.
        if (_isWeb) {

          final webStatus = await probeWebPermission(
            webPositionProbe ??
                () => Geolocator.getCurrentPosition(
                  locationSettings: locateSettings(isWeb: true),
                ).timeout(webLocateTimeout),
          );

          AppLogger.info('[GeolocatorGateway] web-зонд -> $webStatus');

          return webStatus;
        }

        permission =
            await Geolocator.requestPermission().timeout(_requestTimeout);
      }

      if (permission == null) {

        return LocationPermissionStatus.unknown;
      }

      final status = _mapPermission(permission);

      AppLogger.info('[GeolocatorGateway] ensurePermission -> $status');

      return status;

    } catch (error, stack) {

      AppLogger.error(
        'Не удалось проверить разрешение на геолокацию',
        error: error,
        stackTrace: stack,
      );

      return LocationPermissionStatus.unknown;
    }
  }

  /// Web-зонд разрешения настоящим геолокатором: разбор его ответа.
  ///
  /// [Geolocator.requestPermission] на web — это getCurrentPosition
  /// БЕЗ настроек, у которого любая ошибка превращается в
  /// deniedForever. Спрашиваем геолокатор сами и различаем отказ по
  /// ПРАВАМ от невозможности получить фикс:
  ///
  /// - granted — геолокатор ответил (права есть);
  /// - deniedForever — браузер отказал по правам;
  /// - granted — таймаут/недоступность фикса: права при этом
  ///   ВЫДАНЫ (иначе браузер бросил бы PermissionDenied), точную
  ///   причину покажет разовая позиция.
  ///
  /// [call] — вынесен ради теста: `WebSettings.toJson()` отдаёт
  /// `Duration`, который не кодируется в метод-канал, поэтому
  /// web-вызов нельзя прогнать через мок-канал в тесте.
  @visibleForTesting
  static Future<LocationPermissionStatus> probeWebPermission(
    Future<void> Function() call,
  ) async {

    try {

      await call();

      return LocationPermissionStatus.granted;

    } on PermissionDeniedException {

      return LocationPermissionStatus.deniedForever;

    } on TimeoutException {

      AppLogger.warning(
        '[GeolocatorGateway] web-зонд: фикс не пришёл — '
        'права считаем выданными',
      );

      return LocationPermissionStatus.granted;

    } catch (error) {

      AppLogger.warning(
        '[GeolocatorGateway] web-зонд: ${error.runtimeType} — '
        'права считаем выданными',
      );

      return LocationPermissionStatus.granted;
    }
  }


  /// Нужно ли показать системный запрос для текущего статуса.
  ///
  /// [permission] == null — проверка не удалась (канал/API бросил
  /// исключение): спрашиваем. На web — всегда, кроме явного
  /// granted: Permissions API там ненадёжен (см. [ensurePermission]).
  @visibleForTesting
  static bool needsPermissionRequest(
    LocationPermission? permission, {
    bool isWeb = kIsWeb,
  }) {
    if (permission == null) {
      return true;
    }

    if (isWeb) {
      return permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always;
    }

    return shouldRequestPermission(permission);
  }

  /// Безопасный ли контекст (web).
  ///
  /// Геолокация в браузере доступна только в secure context:
  /// https, либо http на localhost/127.0.0.1. `http://<IP>:8092`
  /// (LAN-демо) — небезопасный origin, браузер молча блокирует.
  ///
  /// [base] — параметр ради теста (в тестах `Uri.base` — file://).
  bool get _isSecureContext {
    if (_secureContextOverride != null) {
      return _secureContextOverride;
    }

    return isSecureContext(Uri.base);
  }

  /// Чистая проверка secure context для [uri] (web).
  static bool isSecureContext(Uri uri) {
    if (uri.scheme == 'https') {
      return true;
    }

    final host = uri.host;

    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }

  /// Нужно ли показать системный запрос для текущего статуса (A9,
  /// 17-й проход).
  ///
  /// `unableToDetermine` отдают web-браузеры без Permissions API
  /// (мимо base-канала: его int→enum расширение на этом значении
  /// бросает исключение) — раньше такой статус молча превращался
  /// в denied без единого запроса.
  @visibleForTesting
  static bool shouldRequestPermission(LocationPermission permission) {
    return permission == LocationPermission.denied ||
        permission == LocationPermission.unableToDetermine;
  }

  /// Штатный статус geolocator → статус приложения.
  static LocationPermissionStatus _mapPermission(
    LocationPermission permission,
  ) {
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationPermissionStatus.granted;

      case LocationPermission.deniedForever:
        return LocationPermissionStatus.deniedForever;

      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationPermissionStatus.denied;
    }
  }


  @override
  Future<bool?> isLocationAccuracyReduced() async {
    // Web: getLocationAccuracy не реализован (MissingPlugin) —
    // тихо пропускаем.
    if (_isWeb) {
      return null;
    }

    try {

      final status = await Geolocator.getLocationAccuracy()
          .timeout(_quickCallTimeout);

      if (status == LocationAccuracyStatus.reduced) {
        return true;
      }

      if (status == LocationAccuracyStatus.precise) {
        return false;
      }

      // Android < 12 отдаёт unknown — различить нельзя.
      return null;

    } catch (error) {

      AppLogger.warning(
        '[GeolocatorGateway] getLocationAccuracy недоступен: '
        '${error.runtimeType}',
      );

      return null;
    }
  }


  @override
  Future<UserPosition?> platformLastKnownPosition() async {

    // Web: у geolocator_web нет getLastKnownPosition.
    if (_isWeb) {
      return null;
    }

    try {

      final position = await Geolocator.getLastKnownPosition()
          .timeout(_quickCallTimeout);

      if (position == null) {
        return null;
      }

      return _toUserPosition(position);

    } catch (error) {

      AppLogger.warning(
        '[GeolocatorGateway] getLastKnownPosition недоступен: '
        '${error.runtimeType}',
      );

      return null;
    }
  }

  @override
  Stream<bool> get serviceStatusChanges {

    // Web-реализация не поддерживает поток статуса службы.
    if (_isWeb) {
      return const Stream.empty();
    }

    try {

      return Geolocator.getServiceStatusStream()
          .map((status) => status == ServiceStatus.enabled);

    } catch (error) {

      // Отдельные платформы бросают исключение синхронно.
      AppLogger.warning(
        '[GeolocatorGateway] getServiceStatusStream недоступен: '
        '${error.runtimeType}',
      );

      return const Stream.empty();
    }
  }


  @override
  Stream<UserPosition> get positions {

    try {

      final settings = streamSettings(isWeb: _isWeb);

      AppLogger.info('[GeolocatorGateway] positions stream started');

      // Отмена подписки обязана доходить до платформенного потока:
      // `async*` с `await for` отмену НЕ пробрасывает — подписка
      // геолокации висела после pause/dispose и GPS не гас.
      return Geolocator.getPositionStream(
        locationSettings: settings,
      ).transform(
        StreamTransformer<Position, UserPosition>.fromHandlers(
          handleData: (position, sink) {
            // Самый горячий лог приложения (~1 тик/сек при активном
            // GPS): ленивый вариант + без самих координат (правило
            // logger.dart — координаты пользователя не логируются).
            AppLogger.infoFn(
              () => '[GeolocatorGateway] position '
                  'acc=${position.accuracy.toStringAsFixed(1)}',
            );

            sink.add(_toUserPosition(position));
          },
          handleError: (error, stack, sink) {
            AppLogger.error(
              'Поток геолокации прерван',
              error: error,
              stackTrace: stack,
            );

            // Ошибка уходит подписчикам до закрытия — иначе причина
            // обрыва теряется (LocationService логирует и ретраит).
            sink.addError(error, stack);
            sink.close();
          },
        ),
      );
    } catch (error, stack) {

      AppLogger.error(
        'Поток геолокации прерван',
        error: error,
        stackTrace: stack,
      );

      return const Stream.empty();
    }
  }


  @override
  Future<LocateResult> currentPosition() async {

    final isWeb = _isWeb;

    try {

      AppLogger.info('[GeolocatorGateway] currentPosition requested');

      final position = await Geolocator.getCurrentPosition(
        locationSettings: locateSettings(isWeb: isWeb),
      ).timeout(
        isWeb ? webLocateTimeout : nativeLocateTimeout,
      );

      AppLogger.info('[GeolocatorGateway] currentPosition received');

      return LocatePosition(_toUserPosition(position));

    } on LocationServiceDisabledException {

      AppLogger.warning('[GeolocatorGateway] currentPosition: служба выключена');

      return const LocateServiceOff();

    } on PermissionDeniedException {

      AppLogger.warning('[GeolocatorGateway] currentPosition: нет разрешения');

      return const LocatePermissionDenied();

    } on TimeoutException {

      AppLogger.warning(
        '[GeolocatorGateway] currentPosition: таймаут '
        '(${isWeb ? webLocateTimeout : nativeLocateTimeout.inSeconds}с)',
      );

      return const LocateTimeout();

    } catch (error, stack) {

      // A4 (17-й проход): тип ошибки и платформа — БЕЗ самих
      // координат (правило logger.dart). Раньше здесь стояло
      // экранирование \$error — в лог писались литералы.
      AppLogger.error(
        '[GeolocatorGateway] currentPosition failed: '
        'type=${error.runtimeType} kIsWeb=$isWeb',
        error: error,
        stackTrace: stack,
      );

      return const LocateUnavailable();
    }
  }




  UserPosition _toUserPosition(Position position) {

    // Курс: 0 — «не измерено» и на Android (bearing), и в web
    // (coords.heading) — отличить «на север» от «неизвестно»
    // нельзя, поэтому ноль трактуем как отсутствие курса.
    final rawHeading = position.heading;

    return UserPosition(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      speed: position.speed,
      heading: rawHeading > 0 ? rawHeading : null,
      timestamp: position.timestamp,
    );
  }
}
