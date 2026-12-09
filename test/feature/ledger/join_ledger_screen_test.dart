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
        home: JoinLedgerScreen(openScan: openScan),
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
