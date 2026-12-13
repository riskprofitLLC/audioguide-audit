// Виджет-тесты обёртки плавающих контролов карты
// (MapControlsHoverLock): замок ввода карты живёт, пока палец
// зажат или курсор мыши внутри, и снимается при отпускании/уходе.
//
// На нативных платформах acquire/release — no-op для карты, но
// общий счётчик (map_input_lock_core) ведётся везде, поэтому
// баланс блокировок проверяется напрямую.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/map/presentation/widgets/map_controls_hover_lock.dart';
import 'package:island_guide/features/map/services/map_input_lock_core.dart';

const _box = ValueKey('probe');

Widget _host() => MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(
        body: MapControlsHoverLock(
          child: SizedBox(key: _box, width: 44, height: 44),
        ),
      ),
    );

void main() {
  setUp(() {
    // Счётчик глобальный — сбрасываем перед каждым тестом.
    while (mapInputLockCounter.count > 0) {
      mapInputLockCounter.release();
    }
  });

  testWidgets('рендерит ребёнка без изменений', (tester) async {
    await tester.pumpWidget(_host());

    expect(find.byKey(_box), findsOneWidget);
    expect(mapInputLockCounter.count, 0);
  });

  testWidgets('одиночный тап — замок берётся и отпускается', (tester) async {
    await tester.pumpWidget(_host());

    final center = tester.getCenter(find.byKey(_box));

    await tester.sendEventToBinding(
      PointerDownEvent(position: center, pointer: 1, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 1);

    await tester.sendEventToBinding(
      PointerUpEvent(position: center, pointer: 1, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 0);
  });

  testWidgets('мультитач: два пальца — один замок, снимается после обоих up',
      (tester) async {
    await tester.pumpWidget(_host());

    final center = tester.getCenter(find.byKey(_box));

    for (final pointer in [1, 2]) {
      await tester.sendEventToBinding(
        PointerDownEvent(
          position: center,
          pointer: pointer,
          kind: PointerDeviceKind.touch,
        ),
      );
    }
    await tester.pump();
    expect(mapInputLockCounter.count, 1,
        reason: 'два пальца — одна блокировка (refcount)');

    await tester.sendEventToBinding(
      PointerUpEvent(position: center, pointer: 1, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 1,
        reason: 'один палец отпущен — замок ещё держится');

    await tester.sendEventToBinding(
      PointerUpEvent(position: center, pointer: 2, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 0);
  });

  testWidgets('pointerCancel снимает блокировку', (tester) async {
    await tester.pumpWidget(_host());

    final center = tester.getCenter(find.byKey(_box));

    await tester.sendEventToBinding(
      PointerDownEvent(position: center, pointer: 1, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 1);

    await tester.sendEventToBinding(
      PointerCancelEvent(position: center, pointer: 1, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 0);
  });

  testWidgets('hover мыши берёт и отпускает замок, hover тача — нет',
      (tester) async {
    await tester.pumpWidget(_host());

    final center = tester.getCenter(find.byKey(_box));

    // Hover от тача игнорируется.
    await tester.sendEventToBinding(
      PointerHoverEvent(position: center, pointer: 4, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 0);

    // Hover мыши — замок взят.
    await tester.sendEventToBinding(
      PointerHoverEvent(position: center, pointer: 3, kind: PointerDeviceKind.mouse),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 1);

    // Уход курсора — замок снят.
    await tester.sendEventToBinding(
      PointerHoverEvent(
        position: center + const Offset(500, 500),
        pointer: 3,
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 0);
  });

  testWidgets('dispose при зажатом замке снимает только свою блокировку',
      (tester) async {
    await tester.pumpWidget(_host());

    final center = tester.getCenter(find.byKey(_box));

    // Чужой владелец (например, открытая шторка) держит замок.
    mapInputLockCounter.acquire();
    expect(mapInputLockCounter.count, 1);

    await tester.sendEventToBinding(
      PointerDownEvent(position: center, pointer: 5, kind: PointerDeviceKind.touch),
    );
    await tester.pump();
    expect(mapInputLockCounter.count, 2);

    // Убираем виджет, НЕ отпуская палец.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(mapInputLockCounter.count, 1,
        reason: 'dispose снимает только свою блокировку');

    mapInputLockCounter.release();
    expect(mapInputLockCounter.count, 0);
  });
}
