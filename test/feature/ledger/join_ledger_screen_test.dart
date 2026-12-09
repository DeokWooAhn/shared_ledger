import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_ledger/core/theme/app_theme.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/feature/ledger/join_ledger_screen.dart';
import 'package:shared_ledger/feature/ledger/qr_scan_screen.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');

/// 입장 화면만 띄운다. QR 스캔 화면은 카메라가 있어야 해서 [openScan]을 대신 넣는다.
Future<FakeLedgerRepository> pumpJoin(
  WidgetTester tester, {
  required Future<String?> Function(BuildContext context) openScan,
  String? initialCode,
}) async {
  final ledgers = FakeLedgerRepository();
  final container = createContainer(
    auth: FakeAuthRepository(signedIn: me),
    ledgers: ledgers,
  );
  addTearDown(container.dispose);
  await loadSignedInUser(container);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: JoinLedgerScreen(openScan: openScan, initialCode: initialCode),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ledgers;
}

void main() {
  group('QR로 입장하기', () {
    testWidgets('QR을 읽으면 코드를 적지 않아도 바로 들어간다', (tester) async {
      final ledgers = await pumpJoin(
        tester,
        openScan: (_) async => 'ABCDEFGH23',
      );

      await tester.tap(find.byKey(const Key('scan-invite-qr')));
      await tester.pumpAndSettle();

      expect(ledgers.joins, [(code: 'ABCDEFGH23', uid: 'me')]);
    });

    testWidgets('스캔을 그만두면 아무 일도 일어나지 않는다', (tester) async {
      final ledgers = await pumpJoin(tester, openScan: (_) async => null);

      await tester.tap(find.byKey(const Key('scan-invite-qr')));
      await tester.pumpAndSettle();

      expect(ledgers.joins, isEmpty);
      expect(find.byKey(const Key('invite-code')), findsOneWidget);
    });
  });

  group('초대 링크로 들어왔을 때', () {
    testWidgets('코드가 채워진 채로 열리고 누르지 않아도 들어간다', (tester) async {
      final ledgers = await pumpJoin(
        tester,
        openScan: (_) async => null,
        initialCode: 'ABCDEFGH23',
      );

      expect(ledgers.joins, [(code: 'ABCDEFGH23', uid: 'me')]);
      // 들어가지 못했을 때 손으로 고칠 수 있게 입력란에도 남겨 둔다.
      expect(find.text('ABCDEFGH23'), findsOneWidget);
    });

    testWidgets('이 화면에 머무는 동안 다른 링크로 들어오면 새 코드로 들어간다', (tester) async {
      final ledgers = FakeLedgerRepository();
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      addTearDown(container.dispose);
      await loadSignedInUser(container);

      Future<void> pumpWith(String code) => tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: JoinLedgerScreen(
              openScan: (_) async => null,
              initialCode: code,
            ),
          ),
        ),
      );

      await pumpWith('ABCDEFGH23');
      await tester.pumpAndSettle();
      // 같은 경로라 State가 그대로 쓰이고 initState는 다시 불리지 않는다.
      await pumpWith('ZZZZZZZZ99');
      await tester.pumpAndSettle();

      expect(ledgers.joins, [
        (code: 'ABCDEFGH23', uid: 'me'),
        (code: 'ZZZZZZZZ99', uid: 'me'),
      ]);
    });

    testWidgets('링크로 오지 않았으면 빈 입력란으로 기다린다', (tester) async {
      final ledgers = await pumpJoin(tester, openScan: (_) async => null);

      expect(ledgers.joins, isEmpty);
    });
  });

  group('읽은 QR을 어떻게 할지', () {
    // 화면 자체는 카메라가 있어야 뜨므로, 판단 함수만 실제 경로 위에서 본다.
    Future<BuildContext> pushScanRoute(WidgetTester tester) async {
      late BuildContext scanContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<String>(
                  builder: (inner) {
                    scanContext = inner;
                    return const SizedBox.shrink();
                  },
                ),
              ),
              child: const Text('스캔'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('스캔'));
      await tester.pumpAndSettle();
      return scanContext;
    }

    testWidgets('초대 코드면 돌려주고, 다른 QR이면 계속 비춘다', (tester) async {
      final context = await pushScanRoute(tester);

      expect(
        readScannedQr(
          context,
          const BarcodeCapture(barcodes: [Barcode(rawValue: 'ABCDEFGH23')]),
        ),
        (ScanOutcome.invite, 'ABCDEFGH23'),
      );
      expect(
        readScannedQr(
          context,
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'https://example.com')],
          ),
        ),
        (ScanOutcome.other, null),
      );
    });

    testWidgets('뒤로 간 뒤 늦게 들어온 감지는 무시한다', (tester) async {
      final context = await pushScanRoute(tester);

      // 스캔을 그만둔다. 닫히는 동안에도 카메라는 계속 읽는다.
      Navigator.of(context).pop();
      await tester.pump();

      // 여기서 코드를 돌려주면 부른 쪽이 pop을 불러 아래 입장 화면까지 닫힌다.
      expect(
        readScannedQr(
          context,
          const BarcodeCapture(barcodes: [Barcode(rawValue: 'ABCDEFGH23')]),
        ),
        (ScanOutcome.closing, null),
      );
    });
  });

  group('앱이 물러났을 때', () {
    test('물러난 사이에 카메라가 켜지면 끈다', () {
      // 물러날 때 부른 끄기는 아직 안 켜진 카메라를 보고 아무것도 하지 않는다.
      // 그래서 켜지는 순간을 따로 보고, 그때 앱이 떠 있지 않으면 끈다.
      expect(
        shouldStopCamera(
          lifecycle: AppLifecycleState.inactive,
          isRunning: true,
        ),
        isTrue,
      );
      expect(
        shouldStopCamera(lifecycle: AppLifecycleState.paused, isRunning: true),
        isTrue,
      );
      // 앱이 떠 있으면 켜진 채로 둔다.
      expect(
        shouldStopCamera(lifecycle: AppLifecycleState.resumed, isRunning: true),
        isFalse,
      );
      // 아직 안 켜졌으면 끌 것도 없다.
      expect(
        shouldStopCamera(
          lifecycle: AppLifecycleState.inactive,
          isRunning: false,
        ),
        isFalse,
      );
    });
  });

  group('카메라를 열지 못했을 때', () {
    test('왜 못 여는지에 따라 다른 문구를 보여준다', () {
      expect(
        scanErrorMessage(MobileScannerErrorCode.permissionDenied),
        contains('카메라 권한'),
      );
      expect(
        scanErrorMessage(MobileScannerErrorCode.unsupported),
        contains('손으로 적어'),
      );
      expect(
        scanErrorMessage(MobileScannerErrorCode.genericError),
        contains('다시 시도'),
      );
    });
  });
}
