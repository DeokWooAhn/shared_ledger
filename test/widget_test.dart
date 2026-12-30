import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/widget/month_picker_sheet.dart';
import 'package:shared_ledger/core/widget/member_avatar.dart';
import 'package:shared_ledger/feature/ledger/join_ledger_screen.dart';
import 'package:shared_ledger/domain/repository/ledger_repository.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/activity.dart';
import 'package:shared_ledger/feature/notifications/notifications_screen.dart';
import 'package:shared_ledger/feature/settings/activity_screen.dart';
import 'package:shared_ledger/domain/model/category.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/core/widget/tab_page.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/ledger/ledger_start_screen.dart';
import 'package:shared_ledger/feature/settings/start_settings_screen.dart';
import 'package:shared_ledger/feature/settings/invite_sheet.dart';
import 'package:shared_ledger/feature/summary/summary_screen.dart';

import '../testing/app.dart';
import '../testing/fakes.dart';

const me = AuthUser(uid: 'me');
const partnerLedger = Ledger(
  id: 'l-partner',
  name: '바다네 가계부',
  ownerUid: 'partner',
);

/// 가계부 시작 화면에서 톱니바퀴로 가계부가 없을 때의 설정 화면(앱 테마, 로그아웃·회원 탈퇴)을 연다.
Future<void> openStartSettings(WidgetTester tester) async {
  await tapVisible(tester, const Key('start-settings'));
  await settleRoute(tester);
}

void main() {
  group('로그인', () {
    testWidgets('로그아웃 상태면 로그인 화면을 보여준다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: FakeLedgerRepository(),
      );

      expect(find.byKey(const Key('app-logo')), findsOneWidget);
      expect(findSentence('심플 공유 가계부'), findsOneWidget);
      expect(findSentence('둘이 같이 쓰는 가계부'), findsOneWidget);
      expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
    });

    testWidgets('iOS에서는 Apple 로그인 버튼을 보여주고 누르면 Apple로 로그인한다', (tester) async {
      final auth = FakeAuthRepository();
      await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

      await tester.tap(find.byKey(const Key('sign-in-apple')));
      await settle(tester);

      expect(auth.appleCalls, 1);
      expect(find.byKey(const Key('nickname-field')), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Android에서는 Apple 로그인 버튼을 보여주지 않는다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: FakeLedgerRepository(),
      );

      expect(find.byKey(const Key('sign-in-apple')), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('기기가 다크 모드면 어두운 테마로 그린다', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: FakeLedgerRepository(),
      );

      final context = tester.element(find.byKey(const Key('sign-in-google')));
      expect(Theme.of(context).brightness, Brightness.dark);
    });

    testWidgets('다크 모드에서 Apple 버튼은 흰 바탕에 검정 글자다', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: FakeLedgerRepository(),
      );

      final button = tester.widget<FilledButton>(
        find.byKey(const Key('sign-in-apple')),
      );
      expect(button.style?.backgroundColor?.resolve({}), Colors.white);
      expect(button.style?.foregroundColor?.resolve({}), Colors.black);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Google로 로그인하고 가계부가 없으면 닉네임을 정한 뒤 가계부 시작 화면으로 간다', (
      tester,
    ) async {
      final auth = FakeAuthRepository();
      await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

      await tester.tap(find.byKey(const Key('sign-in-google')));
      await settle(tester);

      expect(auth.googleCalls, 1);
      expect(find.byKey(const Key('nickname-field')), findsOneWidget);
      expect(findSentence('함께 쓸 가계부를 정해요'), findsNothing);

      await saveNickname(tester);

      expect(findSentence('함께 쓸 가계부를 정해요'), findsOneWidget);
    });

    // 로그아웃 때의 빈 목록을 새 계정의 목록으로 읽어, 가계부가 있는 사람도 닉네임 화면을 잠깐 봤다(2026-12-11 리뷰).
    testWidgets('가계부가 있는 계정으로 로그인하면 목록이 늦게 와도 닉네임 화면을 거치지 않고 홈으로 간다', (
      tester,
    ) async {
      final hold = Completer<void>();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: _SlowLedgers(const [
          Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
        ], hold.future),
      );

      await tester.tap(find.byKey(const Key('sign-in-google')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('nickname-field')), findsNothing);
        expect(findSentence('함께 쓸 가계부를 정해요'), findsNothing);
      }

      hold.complete();
      await settle(tester);

      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byKey(const Key('nickname-field')), findsNothing);
    });

    testWidgets('로그인을 취소하면 로그인 화면에 그대로 있다', (tester) async {
      final auth = FakeAuthRepository()..cancelNextSignIn = true;
      await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());

      await tester.tap(find.byKey(const Key('sign-in-google')));
      await settle(tester);

      expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('가계부 시작', () {
    testWidgets('새로 만들면 나를 관리자로, 정한 닉네임을 내 이름표로 저장하고 홈으로 간다', (tester) async {
      final ledgers = FakeLedgerRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-create'));
      await enterVisible(tester, const Key('ledger-name'), ' 하늘바다 가계부 ');
      await tapVisible(tester, const Key('create-ledger'));

      expect(ledgers.created, [
        (
          name: '하늘바다 가계부',
          ownerUid: 'me',
          ownerName: '하늘',
          firstMonth: const YearMonth(2026, 10),
        ),
      ]);
      expect(monthTitle(tester), '10월');
      expect(find.byKey(const Key('invite-suggestion')), findsOneWidget);
      await tapVisible(tester, const Key('invite-later'));
      expect(find.byKey(const Key('invite-suggestion')), findsNothing);
      await tapVisible(tester, const Key('home-invite'));
      await settleRoute(tester);
      expect(find.byType(InviteSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(InviteSheet))).pop();
      await settleRoute(tester);
      expect(find.byKey(const Key('invite-suggestion')), findsNothing);

      await openTab(tester, HomeTab.settings);
      expect(find.text('관리자'), findsOneWidget);
    });

    testWidgets('첫 화면은 두 길만 보여 주고, 고르면 그 화면에서 입력하며 뒤로 가면 돌아온다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository(),
      );
      await saveNickname(tester);

      expect(find.byKey(const Key('start-create')), findsOneWidget);
      expect(find.byKey(const Key('start-join')), findsOneWidget);
      expect(find.byKey(const Key('ledger-name')), findsNothing);
      expect(find.byKey(const Key('invite-code')), findsNothing);

      await openStartPath(tester, const Key('start-join'));
      expect(find.byType(JoinLedgerScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('join-back')));
      await settleRoute(tester);
      expect(find.byType(LedgerStartScreen), findsOneWidget);
    });

    testWidgets('첫 달을 다음 달로 고르면 그 달 가계부로 만들고 그 달을 본다', (tester) async {
      final ledgers = FakeLedgerRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-create'));
      expect(find.text('2026년 10월'), findsOneWidget);
      await tapVisible(tester, const Key('first-month'));
      await tester.drag(
        find.byKey(const Key('month-picker-months')),
        const Offset(0, -monthPickerItemExtent),
      );
      await settle(tester);
      await tester.tap(find.byKey(const Key('month-picker-done')));
      await settle(tester);
      expect(find.text('2026년 11월'), findsOneWidget);
      await tapVisible(tester, const Key('create-ledger'));

      expect(ledgers.created.single.firstMonth, const YearMonth(2026, 11));
      expect(monthTitle(tester), '11월');
    });

    testWidgets('가계부 이름이 비어 있으면 만들지 않고 안내한다', (tester) async {
      final ledgers = FakeLedgerRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-create'));
      await enterVisible(tester, const Key('ledger-name'), '   ');
      await tapVisible(tester, const Key('create-ledger'));

      expect(ledgers.created, isEmpty);
      expect(findSentence('가계부 이름을 입력해 주세요.'), findsOneWidget);
    });

    testWidgets('초대 코드로 참여하면 초대받은 역할로 홈에 들어간다', (tester) async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.viewer,
        );
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-join'));
      await enterVisible(tester, const Key('invite-code'), 'abcd-efgh 23');
      await tapVisible(tester, const Key('join-ledger'));

      expect(ledgers.joins, [(code: 'ABCDEFGH23', uid: 'me')]);
      expect(monthTitle(tester), '10월');

      await openTab(tester, HomeTab.settings);
      expect(find.text('보기 전용'), findsOneWidget);
    });

    testWidgets('기간이 지난 초대 코드면 입력란 아래에 안내하고 화면에 남는다', (tester) async {
      final ledgers = FakeLedgerRepository()
        ..nextJoinFailure = JoinFailure.expired;
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-join'));
      await enterVisible(tester, const Key('invite-code'), 'ABCDEFGH23');
      await tapVisible(tester, const Key('join-ledger'));

      expect(findSentence('기간이 지난 초대 코드예요.\n새 코드를 받아 주세요.'), findsOneWidget);
      expect(find.byType(JoinLedgerScreen), findsOneWidget);
    });

    testWidgets('초대 코드 모양이 아니면 서버에 묻지 않고 안내한다', (tester) async {
      final ledgers = FakeLedgerRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-join'));
      await enterVisible(tester, const Key('invite-code'), 'abc');
      await tapVisible(tester, const Key('join-ledger'));

      expect(ledgers.joins, isEmpty);
      expect(findSentence('초대 코드를 다시 확인해 주세요.'), findsOneWidget);
    });

    testWidgets('참여에 실패한 뒤 같은 코드로 다시 누르면 바로 다시 시도한다', (tester) async {
      // 이전 오류가 남아 있어도 첫 누름이 무시되면 안 된다.
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        )
        ..nextJoinFailure = JoinFailure.unavailable;
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-join'));
      await enterVisible(tester, const Key('invite-code'), 'ABCDEFGH23');
      await tapVisible(tester, const Key('join-ledger'));
      expect(
        findSentence('이 가계부에는 더 들어갈 수 없어요.\n초대한 사람에게 확인해 주세요.'),
        findsOneWidget,
      );

      await tapVisible(tester, const Key('join-ledger'));

      expect(ledgers.joins, hasLength(2));
      expect(find.byType(HomeShell), findsOneWidget);
    });

    testWidgets('두 명이 다 찬 가계부의 코드면 들어갈 수 없다고 안내한다', (tester) async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: const Ledger(
            id: 'l-full',
            name: '가득 찬 가계부',
            ownerUid: 'partner',
            roles: {'someone': MemberRole.editor},
          ),
          role: MemberRole.editor,
        );
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);

      await openStartPath(tester, const Key('start-join'));
      await enterVisible(tester, const Key('invite-code'), 'ABCDEFGH23');
      await tapVisible(tester, const Key('join-ledger'));

      expect(
        findSentence('이 가계부에는 더 들어갈 수 없어요.\n초대한 사람에게 확인해 주세요.'),
        findsOneWidget,
      );
      expect(find.byType(JoinLedgerScreen), findsOneWidget);
    });

    testWidgets('로그아웃에 실패하면 안내하고 화면에 남는다', (tester) async {
      final auth = FakeAuthRepository(signedIn: me)..failNextSignOut = true;
      await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());
      await saveNickname(tester);
      await openStartSettings(tester);

      await tapVisible(tester, const Key('sign-out'));

      expect(findSentence('로그아웃하지 못했어요.\n잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.byType(StartSettingsScreen), findsOneWidget);
    });

    testWidgets('화면 읽기 도구는 입력란을 이름표와 함께 읽는다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository(),
      );
      await saveNickname(tester);

      for (final (open, back, key, label) in [
        (
          const Key('start-create'),
          const Key('create-back'),
          const Key('ledger-name'),
          '가계부 이름',
        ),
        (
          const Key('start-join'),
          const Key('join-back'),
          const Key('invite-code'),
          '초대 코드',
        ),
      ]) {
        await openStartPath(tester, open);
        await scrollTo(tester, key);
        final node = tester.getSemantics(find.byKey(key));
        expect(node.label, contains(label));
        expect(node.flagsCollection.isTextField, isTrue);
        await tester.tap(find.byKey(back));
        await settleRoute(tester);
      }
      semantics.dispose();
    });

    testWidgets('가계부 시작 화면에는 로그아웃·탈퇴가 드러나지 않고, 설정에서 로그아웃한다', (tester) async {
      final auth = FakeAuthRepository(signedIn: me);
      await pumpApp(tester, auth: auth, ledgers: FakeLedgerRepository());
      await saveNickname(tester);

      // 이탈하는 길이라 시작 화면에 드러내지 않는다(2026-12-17).
      expect(find.textContaining('로그아웃'), findsNothing);
      expect(find.textContaining('탈퇴'), findsNothing);

      await openStartSettings(tester);
      await tapVisible(tester, const Key('sign-out'));

      expect(auth.signOutCalls, 1);
      expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
    });

    testWidgets('가계부가 없을 때의 설정은 앱 테마·개인정보처리방침·계정만 두고, 뒤로 가면 시작 화면이다', (
      tester,
    ) async {
      final webPages = FakeWebPageOpener();
      await pumpApp(
        tester,
        webPages: webPages,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository(),
      );
      await saveNickname(tester);

      await tapVisible(tester, const Key('start-settings'));
      await settleRoute(tester);

      expect(find.byKey(const Key('theme-mode')), findsOneWidget);
      await tapVisible(tester, const Key('open-privacy-policy'));
      expect(webPages.opened, hasLength(1));
      await scrollTo(tester, const Key('open-delete-account'));
      expect(find.byKey(const Key('sign-out')), findsOneWidget);
      expect(find.byKey(const Key('open-delete-account')), findsOneWidget);
      expect(find.text('로그인 방법'), findsNothing);

      await tester.tap(find.byTooltip('가계부 시작으로 돌아가기'));
      await settleRoute(tester);
      expect(find.byType(LedgerStartScreen), findsOneWidget);
    });
  });

  group('가계부 홈', () {
    const shared = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'partner',
      roles: {'me': MemberRole.viewer},
    );

    testWidgets('가계부가 있으면 홈 탭에서 이번 달을 보고, 탭은 홈·내역·통계·설정이다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([shared]),
      );

      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(monthTitle(tester), '10월');
      expect(inMonthHeader(find.byType(MemberAvatar)), findsNWidgets(2));
      expect(find.byKey(const Key('home-invite')), findsNothing);
      expect(find.byKey(const Key('add-entry')), findsNothing);
      expect(
        [for (final tab in HomeTab.values) tab.label],
        ['홈', '내역', '통계', '설정'],
      );
    });

    testWidgets('상대가 들어오면 초대가 사라지고 최근 변경에서 기록을 연다', (tester) async {
      final ledgers = FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]);
      final activity = FakeActivityRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
        activity: activity,
      );
      expect(find.byKey(const Key('home-invite')), findsOneWidget);
      ledgers.replaceAll([
        const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          roles: {'partner': MemberRole.editor},
        ),
      ]);
      activity.put([
        Activity(
          id: 'new',
          actorUid: 'partner',
          action: ActivityAction.entryCreate,
          summary: '간식 구입',
          at: DateTime(2026, 10, 15),
        ),
        // 변경 기록에서 숨기는 기록은 더 새것이어도 최근 변경으로 보이지 않는다.
        Activity(
          id: 'hidden',
          actorUid: 'partner',
          action: ActivityAction.memberRename,
          summary: "이름표 '상대' → '바다'",
          at: DateTime(2026, 10, 15, 1),
        ),
      ]);
      await settle(tester);
      expect(find.byKey(const Key('home-invite')), findsNothing);
      expect(inMonthHeader(find.byType(MemberAvatar)), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byKey(const Key('home-recent')),
          matching: find.text('간식 구입'),
        ),
        findsOneWidget,
      );
      await tapVisible(tester, const Key('home-recent'));
      await settleRoute(tester);
      expect(find.byType(ActivityScreen), findsOneWidget);
    });

    testWidgets('머리말의 알림 단추는 변경 기록이 아니라 알림 내역을 연다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([shared]),
      );

      await tester.tap(find.byKey(const Key('home-notifications')));
      await settleRoute(tester);

      expect(find.byType(NotificationsScreen), findsOneWidget);
      expect(find.byType(ActivityScreen), findsNothing);
      // 탭 막대는 그대로 보이고, 홈 탭을 다시 누르면 홈 첫 화면으로 돌아간다.
      await openTab(tester, HomeTab.home);
      await settleRoute(tester);
      expect(find.byType(NotificationsScreen), findsNothing);
    });

    testWidgets('달을 옮기면 내역 탭도 같은 달을 보고, 해를 넘어간다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([shared]),
      );

      for (var i = 0; i < 3; i++) {
        await swipeMonth(tester);
      }
      // 올해가 아닌 달은 연도를 붙인다.
      expect(monthTitle(tester), '2027년 1월');

      await openTab(tester, HomeTab.entries);
      expect(monthTitle(tester), '2027년 1월');
      await swipeMonth(tester, next: false);

      await openTab(tester, HomeTab.home);
      expect(monthTitle(tester), '12월');
    });

    testWidgets('머리말에는 달을 옮기는 화살표가 없고, 달 이름 바로 뒤에 달 고르기 표시가 붙는다', (
      tester,
    ) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([shared]),
      );

      expect(inMonthHeader(find.byType(IconButton)), findsOneWidget);
      expect(inMonthHeader(find.byTooltip('알림')), findsOneWidget);
      final title = tester.getRect(find.byKey(const Key('month-title')));
      final mark = tester.getRect(
        inMonthHeader(find.byIcon(Icons.keyboard_arrow_down)),
      );
      expect(mark.left - title.right, lessThan(8));
    });

    testWidgets('하단 탭 폭을 48 이상으로 유지하고 + 버튼을 막대 오른쪽 위에 띄운다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
        ]),
      );
      await settleRoute(tester);

      await openTab(tester, HomeTab.entries);
      for (final width in [311.0, 312.0, 320.0, 390.0, 599.0]) {
        tester.view.physicalSize =
            Size(width, 844) * tester.view.devicePixelRatio;
        await tester.pump();
        for (final tab in HomeTab.values) {
          final size = tester.getSize(find.byKey(tab.key));
          expect(
            size.width,
            greaterThanOrEqualTo(48),
            reason: '$width · ${tab.name}',
          );
        }
        final bar = tester.getRect(find.byKey(const Key('tab-bar')));
        final add = tester.getRect(find.byKey(const Key('add-entry')));
        expect(bar.width, closeTo(width - 32, 0.01));
        expect(add.right, closeTo(bar.right, 0.01));
        expect(bar.top - add.bottom, closeTo(12, 0.01));
      }
    });

    testWidgets('+ 버튼은 내역 탭에서만 막대 위에 떠 있고 탭을 옮겨도 막대의 위치가 유지된다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
        ]),
      );
      // 첫 화면으로 들어오는 전환이 끝난 뒤에 잰다.
      await settleRoute(tester);
      expect(find.byKey(const Key('add-entry')), findsNothing);
      final bar = tester.getRect(find.byKey(const Key('tab-bar')));
      final home = tester.getRect(find.byKey(HomeTab.home.key));

      await openTab(tester, HomeTab.entries);
      final add = tester.getRect(find.byKey(const Key('add-entry')));
      expect(bar.top - add.bottom, closeTo(12, 0.01));
      expect(add.right, closeTo(bar.right, 0.01));
      expect(tester.getRect(find.byKey(const Key('tab-bar'))), bar);
      expect(tester.getRect(find.byKey(HomeTab.home.key)), home);

      for (final tab in [HomeTab.stats, HomeTab.settings]) {
        await openTab(tester, tab);
        expect(find.byKey(const Key('add-entry')), findsNothing);
        expect(tester.getRect(find.byKey(const Key('tab-bar'))), bar);
        expect(tester.getRect(find.byKey(HomeTab.home.key)), home);
      }
    });

    testWidgets('가계부가 있는 달만 오가고, 사이의 빈 달은 건너뛰며 끝 달에서는 더 밀어도 그대로다', (
      tester,
    ) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          Ledger(
            id: 'l1',
            name: '우리 가계부',
            ownerUid: 'me',
            months: {const YearMonth(2026, 8), const YearMonth(2026, 12)},
          ),
        ]),
      );

      // 이번 달(10월) 가계부가 없어서 가장 가까운 달(앞의 달 8월)부터 본다.
      expect(monthTitle(tester), '8월');
      await swipeMonth(tester, next: false);
      expect(monthTitle(tester), '8월');
      // 이번 달은 추가하지 않아서 내역 탭의 + 버튼도 8월에 적게 한다.
      await openTab(tester, HomeTab.entries);
      expect(find.byKey(const Key('add-entry')), findsOneWidget);
      await openTab(tester, HomeTab.home);

      await swipeMonth(tester);
      expect(monthTitle(tester), '12월');
      await swipeMonth(tester);
      expect(monthTitle(tester), '12월');
    });

    testWidgets('달이 하나도 없는 가계부는 홈·내역 탭에 달 추가를 안내하고 + 버튼을 숨긴다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me', months: {}),
        ]),
      );

      expect(find.byKey(const Key('no-months')), findsOneWidget);
      expect(find.byKey(const Key('add-entry')), findsNothing);
      await openTab(tester, HomeTab.entries);
      expect(find.byKey(const Key('no-months')), findsOneWidget);
    });

    testWidgets('글자를 크게 해도 달 이름이 잘리지 않는다', (tester) async {
      // 달 이름과 오른쪽 여백(Spacer)이 남는 폭을 반씩 나눠 '2026…'으로 잘린 적이 있다.
      for (final scale in [1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          auth: FakeAuthRepository(signedIn: me),
          ledgers: FakeLedgerRepository([shared]),
        );

        final title = tester.renderObject<RenderParagraph>(
          find.byKey(const Key('month-title')),
        );
        expect(title.didExceedMaxLines, isFalse, reason: '글자 배율 $scale');
        expect(
          tester.getRect(find.byKey(const Key('month-title'))).right,
          lessThan(phoneSize.width),
          reason: '글자 배율 $scale',
        );
      }
    });

    testWidgets('고른 탭은 화면 읽기 도구에 선택됨으로 알린다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([shared]),
      );

      await openTab(tester, HomeTab.settings);

      expect(
        tester.getSemantics(find.byKey(HomeTab.settings.key)),
        isSemantics(label: '설정', isSelected: true, isButton: true),
      );
      expect(
        tester.getSemantics(find.byKey(HomeTab.home.key)),
        isSemantics(label: '홈', isSelected: false, isButton: true),
      );
      semantics.dispose();
    });

    testWidgets('넓은 화면에서는 옆 탭 막대로 옮겨 다니고, 고른 탭은 채운 아이콘이다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([shared]),
        size: tabletSize,
      );
      IconData? railIcon(HomeTab tab) =>
          tester.widget<Icon>(find.byKey(tab.key)).icon;

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(railIcon(HomeTab.home), Icons.home);
      expect(railIcon(HomeTab.settings), Icons.settings_outlined);

      await openTab(tester, HomeTab.settings);
      expect(find.text('내 프로필'), findsOneWidget);
      expect(railIcon(HomeTab.home), Icons.home_outlined);
      expect(railIcon(HomeTab.settings), Icons.settings);
    });

    testWidgets('고른 탭은 바탕색 말고도 채운 아이콘과 굵은 이름으로 구분된다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([shared]),
      );
      Finder inTab(HomeTab tab, Finder finder) =>
          find.descendant(of: find.byKey(tab.key), matching: finder);
      FontWeight? weightOf(HomeTab tab) => tester
          .widget<Text>(inTab(tab, find.text(tab.label)))
          .style
          ?.fontWeight;

      expect(inTab(HomeTab.home, find.byIcon(Icons.home)), findsOneWidget);
      expect(
        inTab(HomeTab.settings, find.byIcon(Icons.settings_outlined)),
        findsOneWidget,
      );
      expect(weightOf(HomeTab.home), FontWeight.w700);
      expect(weightOf(HomeTab.settings), FontWeight.w500);

      await openTab(tester, HomeTab.settings);
      expect(
        inTab(HomeTab.home, find.byIcon(Icons.home_outlined)),
        findsOneWidget,
      );
      expect(
        inTab(HomeTab.settings, find.byIcon(Icons.settings)),
        findsOneWidget,
      );
      expect(weightOf(HomeTab.home), FontWeight.w500);
      expect(weightOf(HomeTab.settings), FontWeight.w700);
    });

    testWidgets('설정 탭에서 두 사람의 이름표와 역할을 보고, 로그아웃하면 로그인 화면으로 간다', (tester) async {
      final auth = FakeAuthRepository(signedIn: me);
      await pumpApp(
        tester,
        auth: auth,
        ledgers: FakeLedgerRepository([shared]),
      );

      await openTab(tester, HomeTab.settings);

      expect(find.text('하늘'), findsOneWidget);
      expect(find.text('관리자'), findsOneWidget);
      expect(find.text('바다'), findsOneWidget);
      expect(find.text('보기 전용'), findsOneWidget);
      expect(find.byKey(const Key('create-invite')), findsNothing);

      // 로그아웃은 맨 아래 '계정' 묶음에 바로 있다(2026-12-21).
      await tapVisible(tester, const Key('sign-out'));

      expect(auth.signOutCalls, 1);
      expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
    });

    testWidgets('혼자인 관리자는 설정 탭에서 역할을 골라 초대 코드를 만들 수 있다', (tester) async {
      final ledgers = FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]);
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await openTab(tester, HomeTab.settings);

      expect(find.text('하늘'), findsOneWidget);
      // 아직 아무도 안 들어왔으면 빈 이름표 대신 초대 코드 만들기만 둔다(2026-12-09).
      expect(find.text('초대 전'), findsNothing);
      expect(find.text('함께 쓰는 사람'), findsNothing);

      await tapVisible(tester, const Key('create-invite'));
      await tester.tap(find.text('보기 전용'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('confirm-invite')));
      await settle(tester);

      expect(ledgers.invites, [
        (ledgerId: 'l1', role: MemberRole.viewer, createdBy: 'me'),
      ]);
      expect(find.text('TESTCODE1A'), findsOneWidget);
      expect(findSentence('10월 28일 오후 3:05까지 쓸 수 있어요'), findsOneWidget);
      // 상대가 코드를 적지 않고 비출 수 있게 같은 코드를 QR로도 그린다.
      expect(tester.widget<InviteQr>(find.byType(InviteQr)).code, 'TESTCODE1A');
      expect(find.byKey(const Key('invite-qr')), findsOneWidget);
    });

    group('초대 시트를 띄워 둔 채 상대가 들어오면', () {
      // 앱을 보고 있을 때는 참여 푸시 알림이 화면에 뜨지 않는다. 시트가 대신 알린다.
      const solo = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');

      // 빈자리에 전에 나간 사람('바다')의 이름표가 남은 가계부에서 초대 코드를 만들고, 상대가 들어온 직후까지 간다.
      Future<FakeSettingsRepository> joinWhileOpen(WidgetTester tester) async {
        final ledgers = FakeLedgerRepository([solo]);
        final settings = FakeSettingsRepository();
        await pumpApp(
          tester,
          auth: FakeAuthRepository(signedIn: me),
          ledgers: ledgers,
          settings: settings,
        );
        await openTab(tester, HomeTab.settings);
        await tapVisible(tester, const Key('create-invite'));
        await tester.tap(find.byKey(const Key('confirm-invite')));
        await settle(tester);
        expect(find.byType(InviteQr), findsOneWidget);

        ledgers.joinable['TESTCODE1A'] = (
          ledger: solo,
          role: MemberRole.editor,
        );
        await ledgers.joinWithInvite(code: 'TESTCODE1A', uid: 'partner');
        await settle(tester);
        return settings;
      }

      testWidgets('닉네임이 이름표에 들어오면 시트를 닫고 그 이름으로 알린다', (tester) async {
        final settings = await joinWhileOpen(tester);
        // 이름표가 아직 전에 나간 사람의 이름이라 기다린다.
        expect(find.byType(InviteQr), findsOneWidget);
        expect(findSentence('바다님이 가계부에 들어왔어요.'), findsNothing);

        await settings.nameJoinedSlot(
          ledgerId: 'l1',
          slot: MemberSlot.partner,
          name: '노을',
          uid: 'partner',
        );
        await settle(tester);

        expect(find.byType(InviteQr), findsNothing);
        expect(findSentence('노을님이 가계부에 들어왔어요.'), findsOneWidget);
        expect(find.text('편집자'), findsOneWidget);
      });

      testWidgets('닉네임이 오지 않으면 3초 뒤 시트를 닫고 상대라고 알린다', (tester) async {
        await joinWhileOpen(tester);

        await tester.pump(joinedNameTimeout);
        await settle(tester);

        expect(find.byType(InviteQr), findsNothing);
        expect(findSentence('상대가 가계부에 들어왔어요.'), findsOneWidget);
      });

      testWidgets('기다리는 사이 시트를 닫으면 뒤늦게 아래 화면을 닫지 않는다', (tester) async {
        await joinWhileOpen(tester);

        await tester.tapAt(const Offset(10, 10));
        await settle(tester);
        await tester.pump(joinedNameTimeout);
        await settle(tester);

        expect(find.byType(InviteQr), findsNothing);
        expect(find.byKey(const Key('create-invite')), findsNothing);
        expect(find.text('편집자'), findsOneWidget);
      });
    });

    testWidgets('작은 화면에서도 QR이 든 초대 시트가 넘치지 않는다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
        ]),
        // 작은 화면(아이폰 SE)에서는 QR까지 세로로 쌓으면 자리가 모자란다.
        size: const Size(320, 568),
      );
      await openTab(tester, HomeTab.settings);
      await tapVisible(tester, const Key('create-invite'));
      await tester.tap(find.byKey(const Key('confirm-invite')));
      await settle(tester);

      // 넘치면 위젯 테스트가 예외를 던진다. 시트가 스크롤돼서 넘치지 않아야 한다.
      expect(find.byType(InviteQr), findsOneWidget);
    });

    testWidgets('두 명이 다 찬 가계부에서는 초대 코드를 만들 수 없다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          const Ledger(
            id: 'l1',
            name: '우리 가계부',
            ownerUid: 'me',
            roles: {'partner': MemberRole.editor},
          ),
        ]),
      );
      await openTab(tester, HomeTab.settings);

      expect(find.text('편집자'), findsOneWidget);
      expect(find.byKey(const Key('create-invite')), findsNothing);
    });

    testWidgets('이름표가 생기기 전에 만든 가계부는 역할 이름으로 보여준다', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
        ]),
        settings: FakeSettingsRepository(members: const []),
      );
      await openTab(tester, HomeTab.settings);

      // 이름표가 없으면 이름 자리에도 역할 이름이 와서 역할 칩과 같은 글자가 두 번 보인다.
      expect(find.text('관리자'), findsNWidgets(2));
      // 아무도 안 들어온 자리는 아예 그리지 않는다.
      expect(find.text('상대'), findsNothing);
    });
  });

  group('월 요약', () {
    const ledger = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
    const october = YearMonth(2026, 10);

    // 디자인(design/app/03-summary.png)과 같은 숫자가 나오는 가상의 10월.
    final settings = FakeSettingsRepository(
      categories: const [
        Category(id: 'c-principal', name: '대출원금', countsAsSaving: true),
        Category(id: 'c-interest', name: '대출이자'),
        Category(id: 'c-invest', name: '저축/투자', countsAsSaving: true),
        Category(id: 'c-living', name: '소비'),
      ],
      paymentMethods: const [
        PaymentMethod(
          id: 'p-account',
          name: '공동 통장',
          kind: PaymentKind.account,
        ),
        PaymentMethod(
          id: 'p-auto',
          name: '자동이체',
          kind: PaymentKind.autoTransfer,
        ),
        PaymentMethod(id: 'p-shared', name: '공용 카드', kind: PaymentKind.card),
        PaymentMethod(id: 'p-sky', name: '하늘 카드', kind: PaymentKind.card),
      ],
    );

    PlannedExpense planned(
      String id,
      String categoryId,
      String memberId,
      String paymentMethodId,
      int? amount, {
      bool paid = false,
    }) => PlannedExpense(
      id: id,
      categoryId: categoryId,
      memberId: memberId,
      title: id,
      paymentMethodId: paymentMethodId,
      amount: amount,
      paidOn: paid ? DateTime(2026, 10, 5) : null,
    );

    ExtraExpense extra(String id, String memberId, String method, int amount) =>
        ExtraExpense(
          id: id,
          memberId: memberId,
          title: id,
          paymentMethodId: method,
          amount: amount,
        );

    final designMonth = MonthLedger(
      incomes: const [
        Income(id: 'i1', memberId: 'owner', title: '월급', amount: 3500000),
        Income(id: 'i2', memberId: 'partner', title: '월급', amount: 2300000),
      ],
      plannedExpenses: [
        planned('원금', 'c-principal', 'owner', 'p-auto', 800000, paid: true),
        planned('이자1', 'c-interest', 'partner', 'p-auto', 120000, paid: true),
        planned('이자2', 'c-interest', 'partner', 'p-account', 300000),
        planned('투자', 'c-invest', 'owner', 'p-account', 800000, paid: true),
        planned('통신', 'c-living', 'owner', 'p-shared', 101000),
        planned('보험', 'c-living', 'partner', 'p-shared', 178000),
      ],
      extraExpenses: [
        extra('간식', 'owner', 'p-shared', 5000),
        extra('책', 'partner', 'p-sky', 99000),
        extra('병원', 'owner', 'p-account', 254000),
      ],
      cardBills: const [
        CardBill(
          id: 'b1',
          memberId: 'owner',
          cardId: 'p-shared',
          amount: 600000,
        ),
        CardBill(id: 'b2', memberId: 'owner', cardId: 'p-sky', amount: 253000),
      ],
    );

    Future<void> pumpSummary(
      WidgetTester tester, {
      FakeEntriesRepository? entries,
      FakeSettingsRepository? settings,
      Size size = phoneSize,
    }) => pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([ledger]),
      settings: settings,
      entries: entries,
      size: size,
    );

    testWidgets('그달의 남는 현금·지출·저축·할 일·카드를 보여주고, 고정 지출 소계는 통계 탭에 있다', (
      tester,
    ) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({october: designMonth}),
        settings: settings,
      );

      expect(textOf(tester, const Key('remaining-cash')), '2,973,000원');
      expect(textOf(tester, const Key('cash-in')), '5,800,000원');
      expect(textOf(tester, const Key('cash-out')), '2,827,000원');
      expect(textOf(tester, const Key('spending')), '1,057,000원');
      expect(textOf(tester, const Key('saving')), '1,600,000원');
      // 반쪽 폭 카드라 글자를 키우면 줄이 넘친다. 단어 중간에서 끊기지 않게 keepAll로 그린다.
      expect(findSentence('지출'), findsOneWidget);
      // 지급 전: 계좌 이자 하나와 카드 둘.
      expect(findSentence('지급 전 고정 지출 3건'), findsOneWidget);

      final cards = find.byKey(const Key('card-section'));
      Finder inCards(String text) =>
          find.descendant(of: cards, matching: find.text(text));
      expect(inCards('11월'), findsOneWidget);
      expect(inCards('383,000원'), findsOneWidget);
      expect(inCards('공용 카드'), findsOneWidget);
      expect(inCards('284,000원'), findsOneWidget);
      expect(inCards('하늘 카드'), findsOneWidget);
      expect(inCards('99,000원'), findsOneWidget);
      expect(inCards('10월'), findsOneWidget);
      expect(inCards('853,000원'), findsOneWidget);
      expect(findSentence('11월 출금 예정'), findsOneWidget);
      expect(findSentence('10월 출금 · 신용카드 대금 2건'), findsOneWidget);
      // 결제수단에 있어도 이번 달에 쓰지 않은 카드는 줄을 만들지 않는다.
      expect(find.byKey(const ValueKey('card-p-account')), findsNothing);
      expect(find.byKey(const Key('planned-section')), findsNothing);

      await openTab(tester, HomeTab.stats);
      // 통계 지출 도넛의 범례에 저축을 뺀 고정 지출 분류별 소계가 있다.
      final planned = find.byKey(const Key('spending-section'));
      Finder inPlanned(String text) =>
          find.descendant(of: planned, matching: find.text(text));
      expect(inPlanned('800,000원'), findsNothing);
      expect(inPlanned('420,000원'), findsOneWidget);
      expect(inPlanned('279,000원'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('member-owner')),
          matching: find.text('1,701,000원'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('member-partner')),
          matching: find.text('598,000원'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('구성원별 막대는 두 사람의 고정 지출 비율로 나눠 그린다', (tester) async {
      // 막대 조각에 높이를 주지 않아 막대가 보이지 않은 적이 있다.
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({october: designMonth}),
        settings: settings,
      );
      await openTab(tester, HomeTab.stats);

      final parts = find.descendant(
        of: find.byKey(const Key('member-split')),
        matching: find.byType(DecoratedBox),
      );
      expect(parts, findsNWidgets(2));
      final owner = tester.getSize(parts.first);
      final partner = tester.getSize(parts.last);
      expect(owner.height, 10);
      expect(partner.height, 10);
      expect(owner.width / partner.width, closeTo(1701000 / 598000, 0.05));
    });

    testWidgets('항목이 없는 달은 0원으로 보여주고, 카드가 없으면 카드 영역을 숨긴다', (tester) async {
      await pumpSummary(tester);

      expect(textOf(tester, const Key('remaining-cash')), '0원');
      expect(find.textContaining('적은 항목이 없어요'), findsNothing);
      expect(findSentence('아직 이 달에 적은 항목이 없어요.'), findsNothing);
      expect(find.byKey(const Key('home-invite')), findsOneWidget);
      expect(find.byKey(const Key('invite-suggestion')), findsNothing);
      expect(find.byKey(const Key('card-section')), findsNothing);
      expect(find.byKey(const Key('pending-row')), findsNothing);
    });

    testWidgets('홈에서 누른 금액의 내역과 합계만 열고 닫으면 홈으로 돌아온다', (tester) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({october: designMonth}),
        settings: settings,
      );
      for (final (key, part, total) in [
        ('home-cash', 'cash', '2,973,000원'),
        ('cash-in', 'cashIn', '5,800,000원'),
        ('cash-out', 'cashOut', '2,827,000원'),
        ('home-spending', 'spending', '1,057,000원'),
        ('home-saving', 'saving', '1,600,000원'),
        ('home-unpaid', 'unpaid', '579,000원'),
        ('card-usage', 'cardUsage', '383,000원'),
        ('card-bills', 'cardBills', '853,000원'),
      ]) {
        await tapVisible(tester, Key(key));
        await settleRoute(tester);
        final detail = find.byKey(Key('details-$part'));
        expect(detail, findsOneWidget, reason: key);
        expect(textOf(tester, const Key('details-total')), total, reason: key);
        if (part == 'saving') {
          expect(
            find.descendant(of: detail, matching: find.text('원금')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: detail, matching: find.text('투자')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: detail, matching: find.text('이자1')),
            findsNothing,
          );
        }
        Navigator.of(tester.element(detail)).pop();
        await settleRoute(tester);
        expect(find.byType(SummaryScreen), findsOneWidget);
      }
    });

    testWidgets('받기 전 고정 수입은 현금 유입에서 빠지고 몇 건인지 알린다', (tester) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({
          october: MonthLedger(
            incomes: const [
              Income(id: 'i1', memberId: 'owner', title: '용돈', amount: 50000),
            ],
            fixedIncomes: [
              const FixedIncome(
                id: 'f1',
                memberId: 'owner',
                title: '월급',
                amount: 3000000,
              ),
              FixedIncome(
                id: 'f2',
                memberId: 'partner',
                title: '월급',
                amount: 2000000,
                receivedOn: DateTime(2026, 10, 10),
              ),
            ],
          ),
        }),
        settings: settings,
      );

      expect(textOf(tester, const Key('cash-in')), '2,050,000원');
      expect(findSentence('받기 전 고정 수입 1건은 들어온 돈에서 빠져 있어요'), findsOneWidget);
    });

    testWidgets('금액 미정 고정 지출은 통계 지출에 0원으로 들어가고 따로 알리지 않는다', (tester) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({
          october: MonthLedger(
            plannedExpenses: [
              planned('관리비', 'c-living', 'owner', 'p-account', null),
              planned('통신', 'c-living', 'owner', 'p-account', 50000),
            ],
          ),
        }),
        settings: settings,
      );

      expect(find.byKey(const Key('home-unpriced')), findsOneWidget);
      expect(find.byKey(const Key('home-unpaid')), findsOneWidget);
      await tapVisible(tester, const Key('home-unpriced'));
      await settleRoute(tester);
      final sheet = find.byKey(const Key('details-unpriced'));
      expect(
        find.descendant(of: sheet, matching: find.text('관리비')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('통신')),
        findsNothing,
      );
      Navigator.of(tester.element(sheet)).pop();
      await settleRoute(tester);
      await openTab(tester, HomeTab.stats);
      expect(find.textContaining('금액 미정'), findsNothing);
      expect(textOf(tester, const Key('stats-spending')), '50,000원');
    });

    testWidgets('달을 옮기면 그 달의 요약으로 바뀐다', (tester) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({
          october: designMonth,
          const YearMonth(2026, 11): const MonthLedger(
            incomes: [
              Income(id: 'i1', memberId: 'owner', title: '월급', amount: 1000),
            ],
          ),
        }),
        settings: settings,
      );

      await swipeMonth(tester);

      expect(monthTitle(tester), '11월');
      expect(textOf(tester, const Key('remaining-cash')), '1,000원');
      expect(findSentence('11월 출금 · 신용카드 대금 0건'), findsOneWidget);
    });

    testWidgets('항목을 불러오지 못하면 안내한다', (tester) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository()..failNextWatch = true,
      );

      expect(find.byKey(const Key('summary-failed')), findsOneWidget);
      expect(find.byKey(const Key('remaining-cash')), findsNothing);
    });

    testWidgets('넓은 화면에서는 할 일과 카드를 오른쪽 칸에 둔다', (tester) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({october: designMonth}),
        settings: settings,
        size: tabletSize,
      );

      final cash = tester.getRect(find.byKey(const Key('remaining-cash')));
      final pending = tester.getRect(find.byKey(const Key('pending-row')));
      final cards = tester.getRect(find.byKey(const Key('card-section')));
      expect(pending.left, greaterThan(cash.right));
      expect(pending.top, lessThan(cash.bottom));
      expect(cards.left, pending.left);
    });

    testWidgets('아이패드 세로처럼 덜 넓으면 한 칸으로 둔다', (tester) async {
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({october: designMonth}),
        settings: settings,
        size: const Size(768, 1024),
      );

      final spending = tester.getRect(find.byKey(const Key('spending')));
      final cards = tester.getRect(find.byKey(const Key('card-section')));
      expect(cards.top, greaterThan(spending.bottom));
      expect(cards.width, lessThanOrEqualTo(tabPageMaxWidth));
    });

    testWidgets('본문 폭이 840에 못 미치면 탭 영역이 840을 넘어도 한 칸으로 둔다', (tester) async {
      // 양옆 여백(20씩)을 빼기 전 폭으로 두 칸을 정해, 본문이 800~839일 때도 두 칸이 된 적이 있다.
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({october: designMonth}),
        settings: settings,
        size: const Size(950, 768),
      );
      final page = tester.getSize(find.byType(SummaryScreen)).width;
      expect(page, inInclusiveRange(840, 879), reason: '옆 탭 막대를 뺀 탭 영역 폭');

      final spending = tester.getRect(find.byKey(const Key('spending')));
      final cards = tester.getRect(find.byKey(const Key('card-section')));
      expect(cards.top, greaterThan(spending.bottom));
    });

    testWidgets('320폭에서 글자를 두 배로 키워도 지급 전 금액과 신용카드 소계가 넘치지 않는다', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const amount = 999999999999;
      await pumpSummary(
        tester,
        size: const Size(320, 640),
        settings: settings,
        entries: FakeEntriesRepository({
          october: MonthLedger(
            plannedExpenses: [
              planned('관리비', 'c-living', 'owner', 'p-shared', amount),
            ],
            cardBills: const [
              CardBill(
                id: 'bill',
                memberId: 'owner',
                cardId: 'p-shared',
                amount: amount,
              ),
            ],
          ),
        }),
      );
      for (final key in [
        'home-unpaid',
        'card-usage',
        'card-p-shared',
        'card-bills',
      ]) {
        final row = find.byKey(Key(key));
        await tester.ensureVisible(row);
        await settle(tester);
        final number = find.descendant(
          of: row,
          matching: find.text('999,999,999,999원'),
        );
        expect(number, findsOneWidget, reason: key);
        expect(
          tester.getRect(number).right,
          lessThanOrEqualTo(tester.getRect(row).right + 1),
          reason: key,
        );
        expect(tester.takeException(), isNull, reason: key);
      }
    });

    testWidgets('글자를 크게 해도 넘치지 않는다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpSummary(
        tester,
        entries: FakeEntriesRepository({october: designMonth}),
        settings: settings,
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('remaining-cash')), findsOneWidget);
    });
  });

  group('입력 검사와 문구', () {
    test('가계부 이름: 앞뒤 공백을 빼고 1~40자', () {
      expect(validateLedgerName('우리 가계부'), isNull);
      expect(validateLedgerName('  '), isNotNull);
      expect(validateLedgerName('가' * 40), isNull);
      expect(validateLedgerName('가' * 41), isNotNull);
    });

    test('초대 코드 유효기간은 오전·오후 12시간제로 보여준다', () {
      expect(
        inviteExpiryText(DateTime(2026, 10, 28, 0, 5)),
        '10월 28일 오전 12:05까지 쓸 수 있어요',
      );
      expect(
        inviteExpiryText(DateTime(2026, 10, 28, 12)),
        '10월 28일 오후 12:00까지 쓸 수 있어요',
      );
    });
  });
}

/// 내 가계부 목록을 [hold]가 끝난 뒤에야 보내는 가짜. 로그인 직후 새 계정의 목록이 늦게 오는 순서를 흉내 낸다.
class _SlowLedgers extends FakeLedgerRepository {
  _SlowLedgers(super.initial, this.hold);

  final Future<void> hold;

  @override
  Stream<List<Ledger>> watchMyLedgers(String uid) async* {
    await hold;
    yield* super.watchMyLedgers(uid);
  }
}
