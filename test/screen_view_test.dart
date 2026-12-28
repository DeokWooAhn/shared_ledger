import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/router.dart';

import '../testing/app.dart';
import '../testing/fakes.dart';

void main() {
  const me = AuthUser(uid: 'me', displayName: '하늘');

  testWidgets('탭과 그 위로 쌓인 화면을 열고 닫을 때마다 경로의 틀을 남긴다', (tester) async {
    final events = FakeProductEventsRepository();
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]),
      productEvents: events,
    );
    expect(events.screens, ['/']);

    await openTab(tester, HomeTab.entries);
    await openTab(tester, HomeTab.settings);
    // 같은 탭을 다시 눌러도 화면이 그대로면 다시 남기지 않는다.
    await openTab(tester, HomeTab.settings);
    final router = GoRouter.of(tester.element(find.byType(HomeShell)));
    router.push(Routes.trash).ignore();
    await settleRoute(tester);
    router.pop();
    await settleRoute(tester);

    expect(events.screens, [
      '/',
      '/entries',
      '/settings',
      '/settings/trash',
      '/settings',
    ]);
  });

  testWidgets('초대 링크로 들어와도 초대 코드를 남기지 않는다', (tester) async {
    tester.platformDispatcher.defaultRouteNameTestValue = '/invite/ABCD2345';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final events = FakeProductEventsRepository();
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository(),
      productEvents: events,
    );
    await saveNickname(tester);

    expect(events.screens, contains(Routes.startJoin));
    expect(events.logged.join(), isNot(contains('ABCD2345')));
  });
}
