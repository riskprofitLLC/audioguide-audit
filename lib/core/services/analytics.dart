/// Анонимная аналитика (TASK E4).
///
/// Выключена, пока сборка не задана `--dart-define=ANALYTICS_URL=...`
/// (например, `https://ednar.duckdns.org/audioguide/admin/api/analytics`).
/// Без define — полный no-op: ни сети, ни таймеров, ни хранения.
///
/// Приватность: без идентификаторов устройства и пользователя.
/// `anon` — случайный id на время сессии (не сохраняется), нужен только
/// чтобы отличать сессии друг от друга в пределах одного запуска.
/// События: app_open, poi_open, audio_play. Никаких текстов, поисковых
/// запросов и геолокации.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../utils/logger.dart';

class Analytics {
  Analytics._();

  static const String _endpoint = String.fromEnvironment('ANALYTICS_URL');

  /// Тестовые подмены (в проде не используются).
  @visibleForTesting
  static String? debugEndpoint;
  @visibleForTesting
  static http.Client? debugClient;

  static String get _effectiveEndpoint => debugEndpoint ?? _endpoint;

  static bool get enabled => _effectiveEndpoint.isNotEmpty;

  static final String _anon = _randomId();
  static final List<Map<String, Object?>> _queue = [];
  static Timer? _timer;

  /// Переиспользуемый HTTP-клиент (раньше создавался на каждую
  /// отправку и никогда не закрывался).
  static http.Client? _client;

  /// Потолок очереди при недоступном endpoint: события не копятся
  /// бесконечно, самые старые отбрасываются.
  static const int _maxQueue = 100;

  static String _randomId() {
    final r = Random();
    return List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// Ставит событие в очередь; отправка — пачкой раз в 15 с или при 10 событиях.
  static void track(String event, [Map<String, String>? props]) {
    if (!enabled) return;
    _queue.add({
      'e': event,
      if (props != null && props.isNotEmpty) 'p': props,
      's': _anon,
    });
    if (_queue.length >= 10) {
      unawaited(flush());
      return;
    }
    _timer ??= Timer(const Duration(seconds: 15), () => unawaited(flush()));
  }

  /// Отправляет накопленные события. Ошибки не роняют приложение,
  /// но события не теряются молча: при сбое батч возвращается в
  /// очередь (с потолком [_maxQueue]) и уйдёт со следующей отправкой.
  static Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    if (_queue.isEmpty || !enabled) return;
    final batch = List<Map<String, Object?>>.from(_queue);
    _queue.clear();
    try {
      final client = debugClient ?? (_client ??= http.Client());
      await client
          .post(
            Uri.parse(_effectiveEndpoint),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'events': batch}),
          )
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      AppLogger.warning('[Analytics] отправка не удалась: $e');
      // Возвращаем события в очередь — не теряем их молча.
      _queue.insertAll(0, batch);
      if (_queue.length > _maxQueue) {
        _queue.removeRange(0, _queue.length - _maxQueue);
      }
    }
  }
}
