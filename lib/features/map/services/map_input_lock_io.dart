import 'map_input_lock_core.dart';

/// Заглушка для нативных платформ.
///
/// Там жесты карты корректно блокируются модальным барьером шита,
/// вмешательство не требуется. Счётчик ведём всё равно — чтобы
/// тесты и отладка видели баланс acquire/release.
void acquireMapInputLock() {
  mapInputLockCounter.acquire();
}

void releaseMapInputLock() {
  mapInputLockCounter.release();
}

/// На нативных платформах канвас не перехватывает DOM-события —
/// вмешательство не требуется.
void disablePreviewCanvasPointerEvents() {}

/// Помечает созданную карту как превью (Б6, замечание
/// Sonnet) — на web именно помеченные карты исключаются из
/// DOM hit-test; натив — no-op.
void tagPreviewMapInstance() {}
