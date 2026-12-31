/// Общий счётчик владельцев блокировки ввода карты.
///
/// Замок общий для многих владельцев (шторки POI/маршрута/дерева
/// навигации, обёртки MapControlsHoverLock). Refcount гарантирует,
/// что жесты возвращаются карте только когда отпустили ВСЕ владельцы.
class MapInputLockCounter {
  int _count = 0;

  int get count => _count;

  /// true — счётчик перешёл 0 → 1 (нужно применить блокировку).
  bool acquire() {
    _count++;
    return _count == 1;
  }

  /// true — счётчик дошёл до 0 (нужно снять блокировку).
  bool release() {
    if (_count <= 0) {
      return false;
    }
    _count--;
    return _count == 0;
  }
}

/// Единый счётчик для io- и web-реализаций.
final mapInputLockCounter = MapInputLockCounter();
