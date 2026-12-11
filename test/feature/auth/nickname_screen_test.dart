import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/auth/nickname_screen.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/ledger/create_ledger_screen.dart';
import 'package:shared_ledger/feature/ledger/join_ledger_screen.dart';
import 'package:shared_ledger/feature/ledger/ledger_start_screen.dart';
import 'package:shared_ledger/feature/settings/account_screen.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const partnerLedger = Ledger(
  id: 'l-partner',
  name: '바다네 가계부',
  ownerUid: 'partner',
);

String? nicknameText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const Key('nickname-field')))
    .controller
    ?.text;

void main() {
  testWidgets('가계부가 없으면 로그인 이름을 10자로 잘라 미리 채운 닉네임 화면부터 보여 준다', (tester) async {
    await pumpApp(
      tester,
      auth: FakeAuthRepository(
        signedIn: const AuthUser(uid: 'me', displayName: ' 가나다라마바사아자차카 '),
      ),
      ledgers: FakeLedgerRepository(),
    );

    expect(find.byType(NicknameScreen), findsOneWidget);
    expect(find.byType(LedgerStartScreen), findsNothing);
    expect(findSentence('상대에게 보일 이름을 정해요'), findsOneWidget);
    expect(findSentence('나중에 설정에서 바꿀 수 있어요.'), findsOneWidget);
    expect(nicknameText(tester), '가나다라마바사아자차');
  });

  testWidgets('로그인 이름이 없으면 빈 칸이고, 비운 채 저장하면 안내하고 화면에 남는다', (tester) async {
    final auth = FakeAuthRepository(signedIn: const AuthUser(uid: 'me'));
    await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

    expect(nicknameText(tester), '');

    await tester.tap(find.byKey(const Key('nickname-save')));
    await settle(tester);

    expect(findSentence('닉네임을 입력해 주세요.'), findsOneWidget);
    expect(find.byType(NicknameScreen), findsOneWidget);
    expect(auth.displayNames, isEmpty);
  });

  testWidgets('저장하면 가계부 시작 화면으로 가고, 만든 가계부의 내 이름표가 된다', (tester) async {
    final auth = FakeAuthRepository(
      signedIn: const AuthUser(uid: 'me', displayName: '홍 길동'),
    );
    final ledgers = FakeLedgerRepository();
    await pumpApp(tester, auth: auth, ledgers: ledgers);

    await saveNickname(tester, ' 하늘 ');

    expect(auth.displayNames, ['하늘']);
    expect(find.byType(LedgerStartScreen), findsOneWidget);

    await openStartPath(tester, const Key('start-create'));
    await tapVisible(tester, const Key('create-ledger'));

    expect(ledgers.created.single.ownerName, '하늘');
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('초대 코드로 들어가면 내 자리 이름표를 닉네임으로 바꾼다', (tester) async {
    final ledgers = FakeLedgerRepository()
      ..joinable['ABCDEFGH23'] = (
        ledger: partnerLedger,
        role: MemberRole.editor,
      );
    final settings = FakeSettingsRepository();
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: const AuthUser(uid: 'me')),
      ledgers: ledgers,
      settings: settings,
    );

    await saveNickname(tester, '구름');
    await openStartPath(tester, const Key('start-join'));
    await enterVisible(tester, const Key('invite-code'), 'ABCDEFGH23');
    await tapVisible(tester, const Key('join-ledger'));

    expect(find.byType(HomeShell), findsOneWidget);
    expect(settings.renamedMembers, [
      (
        ledgerId: partnerLedger.id,
        slot: MemberSlot.partner,
        name: '구름',
        uid: 'me',
      ),
    ]);
  });

  testWidgets('저장 검사에서 길다고 나오면 입력란 아래에 알리고 화면에 남는다', (tester) async {
    final auth = FakeAuthRepository(signedIn: const AuthUser(uid: 'me'));
    await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

    // 입력란은 보이는 글자로 6자라 받지만, 저장 검사는 UTF-16 단위로 12라 10을 넘는다.
    await tester.enterText(find.byKey(const Key('nickname-field')), '😀' * 6);
    await tester.tap(find.byKey(const Key('nickname-save')));
    await settle(tester);

    expect(
      find.descendant(
        of: find.byKey(const Key('nickname-field')),
        matching: findSentence('닉네임은 10자까지 쓸 수 있어요.'),
      ),
      findsOneWidget,
    );
    expect(find.byType(NicknameScreen), findsOneWidget);
    expect(auth.displayNames, isEmpty);
  });

  testWidgets('저장하지 못하면 알리고 화면에 남는다', (tester) async {
    final auth = FakeAuthRepository(signedIn: const AuthUser(uid: 'me'))
      ..failNextDisplayName = true;
    await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

    await saveNickname(tester);

    expect(findSentence('닉네임을 저장하지 못했어요.\n잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.byType(NicknameScreen), findsOneWidget);
  });

  testWidgets('닉네임을 정하지 않고 계정 화면을 열었다가 뒤로 가면 시작 화면을 거치지 않고 닉네임 화면으로 돌아온다', (
    tester,
  ) async {
    final auth = FakeAuthRepository(signedIn: const AuthUser(uid: 'me'));
    await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

    await tester.tap(find.byKey(const Key('nickname-account')));
    await settleRoute(tester);
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(find.byKey(const Key('delete-account')), findsOneWidget);

    await tester.tap(find.byTooltip('닉네임 설정으로 돌아가기'));
    // 돌아가는 전환 내내 가계부 시작 화면이 한 번도 그려지지 않는다.
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(LedgerStartScreen), findsNothing);
    }
    expect(find.byType(AccountScreen), findsNothing);
    expect(find.byType(NicknameScreen), findsOneWidget);
    expect(auth.displayNames, isEmpty);
  });

  testWidgets('닉네임을 정하지 않고 계정 화면에서 로그아웃하면 로그인 화면으로 간다', (tester) async {
    final auth = FakeAuthRepository(signedIn: const AuthUser(uid: 'me'));
    await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

    await tester.tap(find.byKey(const Key('nickname-account')));
    await settleRoute(tester);
    await tester.tap(find.byKey(const Key('sign-out')));
    await settleRoute(tester);

    expect(auth.signOutCalls, 1);
    expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
  });

  testWidgets('이미 가계부가 있으면 닉네임 화면 없이 홈으로 간다', (tester) async {
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: const AuthUser(uid: 'me')),
      ledgers: FakeLedgerRepository([
        Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          months: {const YearMonth(2026, 10)},
        ),
      ]),
    );

    expect(find.byType(NicknameScreen), findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('로그인 전에 초대 링크로 들어오면 로그인 → 닉네임 → 입장 화면 순서로 코드가 남아 들어간다', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    final ledgers = FakeLedgerRepository()
      ..joinable['ABCDEFGH23'] = (
        ledger: partnerLedger,
        role: MemberRole.editor,
      );
    final settings = FakeSettingsRepository();
    await pumpApp(tester, auth: auth, ledgers: ledgers, settings: settings);

    await tester.binding.handlePushRoute('/invite/ABCDEFGH23');
    await settle(tester);
    expect(find.byKey(const Key('sign-in-google')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sign-in-google')));
    await settle(tester);
    expect(find.byType(NicknameScreen), findsOneWidget);
    expect(ledgers.joins, isEmpty);

    await saveNickname(tester, '구름');
    await settleRoute(tester);

    // 입장 화면이 코드를 채워 바로 들어가고, 내 이름표를 닉네임으로 바꾼다.
    expect(ledgers.joins, [(code: 'ABCDEFGH23', uid: 'me')]);
    expect(settings.renamedMembers.single.name, '구름');
    expect(find.byType(JoinLedgerScreen), findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('표시 이름 변경이 늦게 와도 닉네임 저장 직후 시작한 자동 입장이 정한 이름으로 이름표를 바꾼다', (
    tester,
  ) async {
    final hold = Completer<void>();
    final auth = FakeAuthRepository(
      signedIn: const AuthUser(uid: 'me', displayName: '옛이름'),
    )..holdDisplayNameEvent = hold.future;
    final ledgers = FakeLedgerRepository()
      ..joinable['ABCDEFGH23'] = (
        ledger: partnerLedger,
        role: MemberRole.editor,
      );
    final settings = FakeSettingsRepository();
    await pumpApp(tester, auth: auth, ledgers: ledgers, settings: settings);

    await tester.binding.handlePushRoute('/invite/ABCDEFGH23');
    await settle(tester);
    expect(find.byType(NicknameScreen), findsOneWidget);

    await saveNickname(tester, ' 구름 ');
    await settleRoute(tester);

    // 로그인 사용자 흐름에는 아직 예전 이름('옛이름')이 남아 있지만, 이름표는 정한 이름으로 바뀐다.
    expect(auth.displayNames, ['구름']);
    expect(find.byType(HomeShell), findsOneWidget);
    expect(ledgers.joins, [(code: 'ABCDEFGH23', uid: 'me')]);
    expect(settings.renamedMembers, [
      (
        ledgerId: partnerLedger.id,
        slot: MemberSlot.partner,
        name: '구름',
        uid: 'me',
      ),
    ]);

    hold.complete();
    await settle(tester);
  });

  testWidgets('표시 이름 변경이 늦게 와도 가계부 목록을 다시 읽지 않아 만들기 화면에 쓰던 이름이 남는다', (
    tester,
  ) async {
    final hold = Completer<void>();
    final auth = FakeAuthRepository(
      signedIn: const AuthUser(uid: 'me', displayName: '옛이름'),
    )..holdDisplayNameEvent = hold.future;
    final ledgers = _CountingLedgerRepository();
    await pumpApp(tester, auth: auth, ledgers: ledgers);

    await saveNickname(tester, '구름');
    await openStartPath(tester, const Key('start-create'));
    await enterVisible(tester, const Key('ledger-name'), '우리 집 가계부');
    final watchesBefore = ledgers.watches;

    // 같은 계정의 새 표시 이름이 이제야 로그인 사용자 흐름으로 온다.
    hold.complete();
    await settleRoute(tester);

    expect(find.byType(CreateLedgerScreen), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('ledger-name')),
              matching: find.byType(TextField),
            ),
          )
          .controller
          ?.text,
      '우리 집 가계부',
    );
    expect(ledgers.watches, watchesBefore);
  });
}

/// 가계부 목록 구독을 몇 번 만들었는지 센다.
class _CountingLedgerRepository extends FakeLedgerRepository {
  int watches = 0;

  @override
  Stream<List<Ledger>> watchMyLedgers(String uid) {
    watches++;
    return super.watchMyLedgers(uid);
  }
}
