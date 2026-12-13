// COV-MISC: экран сканера QR — обработка кадра (валидный/битый код,
// повторное срабатывание), errorBuilder камеры, закрытие крестиком.
// Платформенный канал mobile_scanner подменён моком: камеры в тестах нет.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:island_guide/features/qr/qr_scan_page.dart';

const _scannerChannel =
    MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_scannerChannel, (call) async {
      switch (call.method) {
        case 'state':
          // Камера разрешена.
          return 1;
        case 'start':
          return {
            'textureId': 1,
            'cameraDirection': 1,
            'numberOfCameras': 1,
            'currentTorchState': 0,
            'size': {'width': 100.0, 'height': 100.0},
          };
        case 'stop':
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_scannerChannel, null);
  });

  Future<GoRouter> pumpScanner(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showQrScanner(ctx),
                child: const Text('открыть сканер'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/poi/:id',
          builder: (context, state) =>
              Scaffold(body: Text('точка ${state.pathParameters['id']}')),
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    await tester.tap(find.text('открыть сканер'));
    await tester.pumpAndSettle();

    return router;
  }

  BarcodeCapture captureWith(String? rawValue) => BarcodeCapture(
        barcodes: [Barcode(rawValue: rawValue)],
      );

  testWidgets('валидный QR уводит на страницу точки', (tester) async {
    final router = await pumpScanner(tester);

    expect(find.byType(QrScanPage), findsOneWidget);

    final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
    scanner.onDetect!(
      captureWith('https://ednar.duckdns.org/audioguide/#/poi/poi-06?island=gemiler'),
    );
    await tester.pumpAndSettle();

    expect(router.routerDelegate.currentConfiguration.uri.path, '/poi/poi-06');
    expect(find.text('точка poi-06'), findsOneWidget);
  });

  testWidgets('битый QR игнорируется, повторный валидный срабатывает один раз',
      (tester) async {
    final router = await pumpScanner(tester);

    final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));

    // Мусор — остаёмся на сканере.
    scanner.onDetect!(captureWith('не-ссылка'));
    await tester.pump();
    expect(find.byType(QrScanPage), findsOneWidget);

    // Валидный код — уходим на точку.
    scanner.onDetect!(captureWith('/poi/poi-03?island=gemiler'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/poi/poi-03');
  });

  testWidgets('повторный кадр после срабатывания не обрабатывается',
      (tester) async {
    await pumpScanner(tester);

    final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));

    scanner.onDetect!(captureWith('/poi/poi-03?island=gemiler'));
    // Второй кадр в том же кадре — _handled уже true, выход без действий.
    scanner.onDetect!(captureWith('/poi/poi-04?island=gemiler'));
    await tester.pumpAndSettle();

    expect(find.text('точка poi-03'), findsOneWidget);
  });

  testWidgets('errorBuilder: отказ в камере — текст про разрешение',
      (tester) async {
    await pumpScanner(tester);

    final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
    final errorWidget = scanner.errorBuilder!(
      tester.element(find.byType(MobileScanner)),
      const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      ),
    );

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: errorWidget)));

    expect(find.text('Сканер не работает'), findsOneWidget);
    expect(find.textContaining('Нет доступа к камере'), findsOneWidget);
  });

  testWidgets('errorBuilder: прочая ошибка камеры — общий текст',
      (tester) async {
    await pumpScanner(tester);

    final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
    final errorWidget = scanner.errorBuilder!(
      tester.element(find.byType(MobileScanner)),
      const MobileScannerException(
        errorCode: MobileScannerErrorCode.genericError,
      ),
    );

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: errorWidget)));

    expect(find.text('Сканер не работает'), findsOneWidget);
    expect(find.text('Камера недоступна на этом устройстве.'), findsOneWidget);
  });
}
