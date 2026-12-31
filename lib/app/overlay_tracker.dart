import 'package:flutter/material.dart';

/// Глобальное состояние плавающих оверлеев.
///
/// Мини-плеер живёт в `MaterialApp.builder` — НАД Navigator'ом,
/// поэтому он рисуется и поверх модальных шторок. Чтобы пилюля
/// не дублировала плеер открытой шторки POI, счётчик
/// [modalSheetOpenCount] инкрементируют все обёртки
/// `showModalBottomSheet` (map_taps, дерево навигации, легенда).
final ValueNotifier<int> modalSheetOpenCount = ValueNotifier<int>(0);

/// Открыта ли шторка настроек (S2).
///
/// Пятый пункт капсулы — не роут, поэтому selectedIndex на него
/// не указывает никогда: без флага «Настройки» не подсвечивалась
/// при открытии своей шторки (жалоба владельца). Флаг держит
/// showSettingsSheet, поэтому подсветка работает из любого места
/// открытия (капсула, AppBar «Избранного», строка главной).
final ValueNotifier<bool> settingsSheetOpen = ValueNotifier<bool>(false);

/// Видимость мини-плеера (трек играет, пользователь не на
/// странице своего POI, модальных шторок нет).
///
/// Контролы карты слушают нотификатор и поднимаются над пилюлей
/// (A2c): без него зум/GPS и карточка навигации перекрывались.
final ValueNotifier<bool> miniPlayerVisible = ValueNotifier<bool>(false);

/// Счётчик повторных тапов по уже активной вкладке «Поиск»
/// (P0-1, 6-й проход). Шелл инкрементит его, когда вкладка
/// «Поиск» уже подсвечена: адрес /map?search=1 при закрытой
/// шторке не пересобирает страницу, и обычный переход ничего бы не сделал.
/// MapPage слушает счётчик и открывает шторку заново.
final ValueNotifier<int> searchSheetRequest = ValueNotifier<int>(0);

// --- Большие аудио-плееры на экране ------------------------------

// Жалоба владельца: на странице POI рядом с большим плеером
// появлялся второй маленький. Пилюля мини-плеера прячется по
// маршруту своей точки, но большой плеер того же трека может быть
// на экране и в другом виде (шторка POI на карте, «Сейчас играет»).
// Поэтому каждый AudioGuidePlayer регистрирует свой трек здесь, а
// мини-плеер молчит, пока трек показан большим плеером — два
// аудиоплеера одновременно не живут ни в одной раскладке.

final Map<String, int> _fullAudioSurfaces = <String, int>{};

/// События реестра больших плееров: мини-плеер пересчитывает
/// видимость сразу, не дожидаясь сторонней перестройки.
final ValueNotifier<int> fullAudioSurfacesRevision = ValueNotifier<int>(0);

bool fullAudioSurfaceShows(String assetPath) {
  return (_fullAudioSurfaces[assetPath] ?? 0) > 0;
}

void _fullAudioSurfaceAdd(String assetPath) {
  _fullAudioSurfaces[assetPath] = (_fullAudioSurfaces[assetPath] ?? 0) + 1;

  fullAudioSurfacesRevision.value++;
}

void _fullAudioSurfaceRemove(String assetPath) {
  final left = (_fullAudioSurfaces[assetPath] ?? 0) - 1;

  if (left > 0) {
    _fullAudioSurfaces[assetPath] = left;
  } else {
    _fullAudioSurfaces.remove(assetPath);
  }

  fullAudioSurfacesRevision.value++;
}

/// Снимает все регистрации — между тестами.
@visibleForTesting
void resetFullAudioSurfacesForTests() {
  _fullAudioSurfaces.clear();
}

/// Регистрация БОЛЬШОГО плеера на время жизни виджета: создаётся в
/// initState, закрывается в dispose — на всех путях ухода трек из
/// реестра уходит вместе с виджетом.
class FullAudioSurface {
  FullAudioSurface(this.assetPath) {
    _fullAudioSurfaceAdd(assetPath);
  }

  final String assetPath;

  bool _closed = false;

  void close() {
    if (_closed) return;

    _closed = true;

    _fullAudioSurfaceRemove(assetPath);
  }
}

// --- TASK V: одновременно ОДНА модальная поверхность -------------

final List<_OpenModalSurface> _openModalSurfaces = <_OpenModalSurface>[];

int _nextModalSurfaceId = 0;

class _OpenModalSurface {
  _OpenModalSurface(this.id, this.parentId, this.close);

  final int id;

  /// Поверхность, ВНУТРИ которой открыта эта (вложенный диалог своей
  /// шторки): её закрывание новую поверхность не трогает.
  final int? parentId;

  /// Закрывает свою поверхность через СВОЙ навигатор — не глобальный
  /// хак: страницы из шторок открываются уже после её закрытия,
  /// поэтому pop всегда уходит именно ей. Будущее pop'а позволяет
  /// дождаться анимации закрытия прежде чем открывать новую
  /// поверхность (TASK V).
  final Future<bool> Function() close;

  bool closed = false;
}

void _closeEntry(_OpenModalSurface entry) {
  if (entry.closed) {
    return;
  }

  entry.closed = true;

  _openModalSurfaces.remove(entry);

  try {
    entry.close();
  } catch (_) {
    // Поверхность уже ушла барьером или «Назад» — закрывашка устарела.
  }
}

/// Закрывает поверхность и ДОЖДАЁТСЯ её закрытия.
///
/// Ждать обязательно: push новой поверхности в навигатор, где ещё
/// идёт анимация pop старой, отменяет pop — обе остаются в дереве.
Future<void> _closeEntryAndWait(_OpenModalSurface entry) {
  if (entry.closed) {
    return Future<void>.value();
  }

  entry.closed = true;

  _openModalSurfaces.remove(entry);

  try {
    return entry.close().then((_) {}, onError: (_) {});
  } catch (_) {
    // Поверхность уже ушла барьером или «Назад» — закрывашка устарела.
    return Future<void>.value();
  }
}

/// Цепочка предков поверхности: она сама + все уровни вложенности.
Set<int> _ancestorChain(int? surfaceId) {
  final chain = <int>{};

  var current = surfaceId;

  while (current != null && chain.add(current)) {
    _OpenModalSurface? entry;

    for (final candidate in _openModalSurfaces) {
      if (candidate.id == current) {
        entry = candidate;

        break;
      }
    }

    current = entry?.parentId;
  }

  return chain;
}

/// Число открытых модальных поверхностей (диагностика и тесты).
int get openModalSurfaceCount => _openModalSurfaces.length;

/// Сбрасывает реестр между тестами: закрывашки прошлых тестов не
/// должны всплывать в следующем.
@visibleForTesting
void resetModalSurfacesForTests() {
  _openModalSurfaces.clear();
}

/// Закрывает все открытые поверхности вне цепочки предков
/// [parentSurfaceId] и ДОЖДАЁТСЯ их закрытия (TASK V).
///
/// Новую поверхность открываем только после этого: push в
/// навигатор с незавершённым pop отменяет pop, и две шторки
/// сосуществуют (регрессия поймана single_modal_surface_test).
///
/// null — закрывать нечего: вызывающий открывает поверхность сразу,
/// без асинхронного разрыва.
Future<void>? closeUnrelatedModalSurfaces(int? parentSurfaceId) {
  if (_openModalSurfaces.isEmpty) {
    return null;
  }

  final keep = _ancestorChain(parentSurfaceId);

  final futures = <Future<void>>[];

  for (final entry in _openModalSurfaces.toList()) {
    if (!keep.contains(entry.id)) {
      futures.add(_closeEntryAndWait(entry));
    }
  }

  if (futures.isEmpty) {
    return null;
  }

  return Future.wait(futures);
}

/// Регистрирует новую модальную поверхность (TASK V).
///
/// Закрытие чужих поверхностей делает отдельный вызов
/// [closeUnrelatedForContext] ДО этого — иначе push наложится
/// на незавершённый pop и обе поверхности останутся в дереве.
/// Контент обязан быть обёрнут в [ActiveModalScope] с выданным
/// идентификатором — иначе вложенный диалог не узнает родителя и
/// закроет свою же шторку.
///
/// Вариант с УЖЕ снятыми родителем и навигатором: значения читаются
/// до асинхронного ожидания, поэтому BuildContext не пересекает
/// async-разрыв (use_build_context_synchronously).
int registerModalSurface(int? parentSurfaceId, NavigatorState navigator) {
  final id = ++_nextModalSurfaceId;

  _openModalSurfaces.add(
    _OpenModalSurface(id, parentSurfaceId, () => navigator.maybePop()),
  );

  return id;
}

int beginSingleModalSurface(
  BuildContext context, {
  bool rootNavigator = false,
}) {
  return registerModalSurface(
    ActiveModalScope.maybeIdOf(context),
    Navigator.of(context, rootNavigator: rootNavigator),
  );
}

/// Снимает регистрацию поверхности по идентификатору — идемпотентно,
/// безопасно и из `whenComplete`, и из `catch`.
void endSingleModalSurface(int surfaceId) {
  _openModalSurfaces.removeWhere((entry) => entry.id == surfaceId);
}

/// Закрывает ВСЕ открытые модальные поверхности (TASK V/R1b).
///
/// Тап по любому пункту пилюли гасит поверхность и только потом
/// уходит в переход: иначе шторка остаётся висеть поверх нового
/// экрана (жалоба владельца).
void dismissAllModalSurfaces() {
  for (final entry in _openModalSurfaces.toList()) {
    _closeEntry(entry);
  }
}

/// Метка модальной поверхности в дереве виджетов.
///
/// Новая поверхность открывается либо контекстом ВНУТРИ старой
/// (диалог из шторки), либо снаружи (шторка из страницы): по метке
/// определяется цепочка предков, и закрывается только то, что к
/// новой поверхности не относится.
class ActiveModalScope extends InheritedWidget {
  const ActiveModalScope({
    super.key,
    required this.surfaceId,
    required super.child,
  });

  final int surfaceId;

  static int? maybeIdOf(BuildContext context) {
    return context
        .getInheritedWidgetOfExactType<ActiveModalScope>()
        ?.surfaceId;
  }

  @override
  bool updateShouldNotify(ActiveModalScope oldWidget) =>
      oldWidget.surfaceId != surfaceId;
}
