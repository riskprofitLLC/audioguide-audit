// Плавное перемещение активного чипа влево (замечания Sonnet, п.3):
// чип едет от текущей позиции к левому краю за 300–340 мс,
// остальные раздвигаются, едущий — поверх, Reduce Motion — мгновенно.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/app/theme.dart';
import 'package:island_guide/features/home/presentation/widgets/scrollable_chip_rail.dart';

const items = [
  (id: 'a', label: 'Первый регион'),
  (id: 'b', label: 'Второй регион'),
  (id: 'c', label: 'Третий регион'),
];

class _Host extends StatefulWidget {
  const _Host({required this.activeId, this.disableAnimations = false});

  final String activeId;
  final bool disableAnimations;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String _active = widget.activeId;

  @override
  void didUpdateWidget(covariant _Host oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeId != widget.activeId) {
      _active = widget.activeId;
    }
  }

  @override
  Widget build(BuildContext context) => MediaQuery(
        data: MediaQueryData(disableAnimations: widget.disableAnimations),
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: ScrollableChipRail(
                  items: items,
                  activeId: _active,
                  onSelect: (id) => setState(() => _active = id),
                  tall: true,
                ),
              ),
            ),
          ),
        ),
      );
}

void main() {
  testWidgets('после переключения активный чип оказывается слева',
      (tester) async {
    tester.view.physicalSize = const Size(300, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const _Host(activeId: 'b'));
    await tester.pumpAndSettle();

    // «Тап» по третьему чипу (вне видимой зоны — меняем activeId извне):
    // он станет активным и поедет влево.
    await tester.pumpWidget(const _Host(activeId: 'c'));
    await tester.pumpAndSettle();

    final endLeft = tester.getRect(find.text('Третий регион')).left;
    final bLeft = tester.getRect(find.text('Второй регион')).left;
    final aLeft = tester.getRect(find.text('Первый регион')).left;

    expect(endLeft, lessThan(aLeft),
        reason: 'финал: активный чип слева от остальных');
    expect(aLeft, lessThan(bLeft),
        reason: 'финал: остальные сохранили исходный порядок (a перед b)');
  });

  testWidgets(
      'повторный тап во время анимации продолжает движение из текущих позиций',
      (tester) async {
    tester.view.physicalSize = const Size(300, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const _Host(activeId: 'b'));
    await tester.pumpAndSettle();

    // b → c, середина анимации, затем c → a (повторный «тап»).
    await tester.pumpWidget(const _Host(activeId: 'c'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.pumpWidget(const _Host(activeId: 'a'));
    await tester.pumpAndSettle();

    final aLeft = tester.getRect(find.text('Первый регион')).left;
    final cLeft = tester.getRect(find.text('Третий регион')).left;

    expect(aLeft, lessThan(cLeft),
        reason: 'после повторного тапа активным стал «a» и он слева');
  });

  testWidgets('Reduce Motion: перестановка мгновенная', (tester) async {
    tester.view.physicalSize = const Size(300, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const _Host(activeId: 'b', disableAnimations: true),
    );
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      const _Host(activeId: 'c', disableAnimations: true),
    );
    await tester.pump(); // один кадр — без анимации уже финал

    final cLeft = tester.getRect(find.text('Третий регион')).left;
    final bLeft = tester.getRect(find.text('Второй регион')).left;

    expect(cLeft, lessThan(bLeft),
        reason: 'при Reduce Motion активный чип сразу слева, без полёта');
  });

  group('lerpChipSelection (null-safe прерывание анимации)', () {
  test('оба значения есть — обычная интерполяция', () {
    expect(lerpChipSelection(0.2, 1.0, 0.5), closeTo(0.6, 1e-9));
    expect(lerpChipSelection(1.0, 0.0, 0.25), closeTo(0.75, 1e-9));
  });

  test('нет «откуда» — стартует из «куда» и стоит на месте (без non-null assertion)', () {
    expect(lerpChipSelection(null, 1.0, 0.5), 1.0);
    expect(lerpChipSelection(null, 0.0, 0.5), 0.0);
  });

  test('нет обоих — 0', () {
    expect(lerpChipSelection(null, null, 0.5), 0.0);
  });
  });
}
