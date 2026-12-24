import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/auth/sign_in_screen.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

// 홈 틀이 이미 허락한 기기를 언제 등록하는지 앱 전체로 본다.

const me = AuthUser(uid: 'me');
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');

/// 등록을 부른 횟수를 세는 가짜.
class CountingPushRepository extends FakePushRepository {
  int registers = 0;

  @override
  Future<bool> registerDevice(String uid) {
    registers++;
    return super.registerDevice(uid);
  }
}

void main() {
  testWidgets('이미 허락한 기기는 홈이 열릴 때 묻지 않고 한 번만 등록한다', (tester) async {
    final push = CountingPushRepository()..answered = true;
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([mine]),
      push: push,
    );

    expect(push.tokensOf('me'), ['device-token-1']);
    for (final tab in HomeTab.values.reversed) {
      await openTab(tester, tab);
    }
    expect(push.registers, 1);
    expect(push.asks, 0);
  });

  testWidgets('로그아웃했다가 다시 로그인하면 새 기기 토큰으로 다시 등록한다', (tester) async {
    final auth = FakeAuthRepository(signedIn: me);
    final push = CountingPushRepository()..answered = true;
    await pumpApp(
      tester,
      auth: auth,
      ledgers: FakeLedgerRepository([mine]),
      push: push,
    );

    // 로그아웃하면 기기 토큰을 없앤다(SignOutUseCase).
    await push.forgetDevice();
    await auth.signOut();
    await settleRoute(tester);
    expect(find.byType(SignInScreen), findsOneWidget);

    await auth.signInWithGoogle();
    await settleRoute(tester);

    expect(find.byType(HomeShell), findsOneWidget);
    expect(push.registers, 2);
    expect(push.tokensOf('me'), contains('device-token-2'));
    expect(push.asks, 0);
  });

  testWidgets('아직 묻지 않았거나 허락하지 않은 기기에는 권한 창을 띄우지 않고 등록하지 않는다', (tester) async {
    for (final answered in [null, false]) {
      final push = CountingPushRepository()..answered = answered;
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([mine]),
        push: push,
      );

      expect((push.asks, push.registers), (0, 0));
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('등록하지 못해도 홈에 알리지 않는다', (tester) async {
    final push = CountingPushRepository()
      ..answered = true
      ..online = false;
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([mine]),
      push: push,
    );

    expect(push.registers, 1);
    expect(find.byType(HomeShell), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });
}
