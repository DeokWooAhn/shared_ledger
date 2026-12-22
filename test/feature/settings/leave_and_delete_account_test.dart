import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/deletion_feedback.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/ledger/ledger_start_screen.dart';
import 'package:shared_ledger/feature/settings/delete_account_screen.dart';
import 'package:shared_ledger/feature/settings/settings_screen.dart';
import 'package:shared_ledger/feature/settings/start_settings_screen.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const me = AuthUser(uid: 'me', signInMethod: SignInMethod.google);

// 이름표는 가짜 설정 저장소의 기본값(owner 자리 '하늘', partner 자리 '바다')이다.
const shared = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  roles: {'partner-uid': MemberRole.editor},
);
const solo = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const asEditor = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'partner-uid',
  roles: {'me': MemberRole.editor},
);

Future<void> pumpSettings(
  WidgetTester tester,
  FakeLedgerRepository ledgers, {
  FakeAuthRepository? auth,
  FakeDeletionFeedbackRepository? deletionFeedback,
}) async {
  await pumpApp(
    tester,
    auth: auth ?? FakeAuthRepository(signedIn: me),
    ledgers: ledgers,
    deletionFeedback: deletionFeedback,
  );
  await openTab(tester, HomeTab.settings);
}

Finder inDialog(Finder finder) =>
    find.descendant(of: find.byType(AlertDialog), matching: finder);

/// 설정의 '계정' 묶음에서 회원 탈퇴 페이지를 연다.
Future<void> openDeleteAccount(WidgetTester tester) async {
  await tapVisible(tester, const Key('open-delete-account'));
  await settleRoute(tester);
}

/// 탈퇴하기 단추를 누를 수 있는지.
bool canConfirm(WidgetTester tester) => tester
    .widget<FilledButton>(find.byKey(const Key('delete-account-confirm')))
    .enabled;

/// 회원 탈퇴 페이지의 펼침 목록에서 사유를 고른다.
Future<void> chooseReason(WidgetTester tester, DeletionReason reason) async {
  await tapVisible(tester, const Key('delete-reason'));
  await tester.tap(find.byKey(Key('delete-reason-${reason.name}')));
  await settle(tester);
}

/// 회원 탈퇴 페이지에서 사유(자주 쓰지 않아요)를 고르고 동의한 뒤 탈퇴하기를 누른다.
Future<void> confirmDeleteAccount(WidgetTester tester) async {
  await chooseReason(tester, DeletionReason.rarelyUsed);
  await tapVisible(tester, const Key('delete-agree'));
  await tapVisible(tester, const Key('delete-account-confirm'));
}

void main() {
  group('가계부 나가기', () {
    testWidgets('관리자가 나가면 상대에게 관리자를 넘긴다고 묻고, 나가면 시작 화면에서 초대 코드로 다시 들어갈 수 있다', (
      tester,
    ) async {
      final ledgers = FakeLedgerRepository([shared]);
      await pumpSettings(tester, ledgers);

      await tapVisible(tester, const Key('leave-ledger'));
      expect(inDialog(find.text('가계부에서 나갈까요?')), findsOneWidget);
      expect(
        inDialog(
          findSentence(
            "나가면 '바다'에게 관리자를 넘겨요.\n"
            '내가 적은 내역은 가계부에 남아요.\n'
            '다시 들어오려면 새 초대 코드를 받아 주세요.',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('leave-ledger-confirm')));
      await settleRoute(tester);

      expect(ledgers.leaves, [(ledgerId: 'l1', uid: 'me')]);
      expect(find.byType(LedgerStartScreen), findsOneWidget);
      expect(find.byKey(const Key('start-join')), findsOneWidget);
      expect(findSentence('가계부에서 나왔어요.'), findsOneWidget);
    });

    testWidgets('초대로 들어온 사람은 관리자에게 새 코드를 받으라고 안내받고 나간다', (tester) async {
      final ledgers = FakeLedgerRepository([asEditor]);
      await pumpSettings(tester, ledgers);

      await tapVisible(tester, const Key('leave-ledger'));
      expect(
        inDialog(
          findSentence(
            '나가면 이 가계부를 더 볼 수 없어요.\n'
            '내가 적은 내역은 가계부에 남아요.\n'
            '다시 들어오려면 관리자에게 새 초대 코드를 받아 주세요.',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('leave-ledger-confirm')));
      await settleRoute(tester);

      expect(find.byType(LedgerStartScreen), findsOneWidget);
    });

    testWidgets('혼자 쓰는 관리자는 가계부가 지워진다는 확인을 받고 나간다', (tester) async {
      final ledgers = FakeLedgerRepository([solo]);
      await pumpSettings(tester, ledgers);

      await tapVisible(tester, const Key('leave-ledger'));
      expect(inDialog(find.text('가계부를 지울까요?')), findsOneWidget);
      expect(inDialog(find.text('지우고 나가기')), findsOneWidget);
      await tester.tap(find.byKey(const Key('leave-ledger-confirm')));
      await settleRoute(tester);

      expect(find.byType(LedgerStartScreen), findsOneWidget);
      expect(findSentence('가계부를 지우고 나왔어요.'), findsOneWidget);
    });

    testWidgets('확인 창에서 취소하면 나가지 않는다', (tester) async {
      final ledgers = FakeLedgerRepository([shared]);
      await pumpSettings(tester, ledgers);

      await tapVisible(tester, const Key('leave-ledger'));
      await tester.tap(find.byKey(const Key('leave-ledger-cancel')));
      await settle(tester);

      expect(ledgers.leaves, isEmpty);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('연결이 없으면 나가지 못했다고 알리고 설정 탭에 남는다', (tester) async {
      final ledgers = FakeLedgerRepository([shared])..offline = true;
      await pumpSettings(tester, ledgers);

      await tapVisible(tester, const Key('leave-ledger'));
      await tester.tap(find.byKey(const Key('leave-ledger-confirm')));
      await settle(tester);

      expect(
        findSentence('인터넷에 연결된 뒤에 다시 시도해 주세요.\n가계부 나가기는 연결돼 있을 때만 돼요.'),
        findsOneWidget,
      );
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });

  group('탈퇴', () {
    testWidgets(
      '회원 탈퇴 페이지에서 사유를 고르고(기타면 적고) 동의해야 탈퇴할 수 있고, 탈퇴하면 사유를 남기고 로그인 화면으로 간다',
      (tester) async {
        final auth = FakeAuthRepository(signedIn: me);
        final ledgers = FakeLedgerRepository([shared]);
        final feedback = FakeDeletionFeedbackRepository();
        await pumpSettings(
          tester,
          ledgers,
          auth: auth,
          deletionFeedback: feedback,
        );
        await openDeleteAccount(tester);

        expect(find.byType(DeleteAccountScreen), findsOneWidget);
        expect(findSentence('혼자 쓰는 가계부는 모든 내역과 함께 지워져요.'), findsOneWidget);
        // 확인 창은 더 띄우지 않으니 사유와 동의 전에는 누를 수 없다.
        await scrollTo(tester, const Key('delete-account-confirm'));
        expect(canConfirm(tester), isFalse);

        await chooseReason(tester, DeletionReason.other);
        expect(find.byKey(const Key('delete-reason-detail')), findsOneWidget);
        await tapVisible(tester, const Key('delete-agree'));
        // 기타는 이유를 적어야 누를 수 있다.
        expect(canConfirm(tester), isFalse);
        await enterVisible(
          tester,
          const Key('delete-reason-detail'),
          ' 가상의 이유 ',
        );
        await settle(tester);
        expect(canConfirm(tester), isTrue);
        // 동의를 끄면 다시 누를 수 없다.
        await tapVisible(tester, const Key('delete-agree'));
        expect(canConfirm(tester), isFalse);
        await tapVisible(tester, const Key('delete-agree'));

        await tapVisible(tester, const Key('delete-account-confirm'));
        await settleRoute(tester);

        expect((auth.reauthCalls, auth.deleteCalls), (1, 1));
        expect(ledgers.leaves, [(ledgerId: 'l1', uid: 'me')]);
        expect(feedback.saved, [
          const DeletionFeedback(
            reason: DeletionReason.other,
            detail: '가상의 이유',
          ),
        ]);
        expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
        expect(findSentence('탈퇴했어요.\n그동안 고마웠어요.'), findsOneWidget);
      },
    );

    testWidgets('기타가 아닌 사유로 바꾸면 적었던 글은 남기지 않는다', (tester) async {
      final feedback = FakeDeletionFeedbackRepository();
      await pumpSettings(
        tester,
        FakeLedgerRepository([shared]),
        deletionFeedback: feedback,
      );
      await openDeleteAccount(tester);

      await chooseReason(tester, DeletionReason.other);
      await enterVisible(tester, const Key('delete-reason-detail'), '가상의 이유');
      await settle(tester);
      await chooseReason(tester, DeletionReason.switchedApp);
      expect(find.byKey(const Key('delete-reason-detail')), findsNothing);
      await tapVisible(tester, const Key('delete-agree'));
      await tapVisible(tester, const Key('delete-account-confirm'));
      await settleRoute(tester);

      expect(feedback.saved, [
        const DeletionFeedback(reason: DeletionReason.switchedApp),
      ]);
    });

    testWidgets('기타 이유를 적다가 입력란 밖을 누르면 키보드를 내린다', (tester) async {
      await pumpSettings(tester, FakeLedgerRepository([shared]));
      await openDeleteAccount(tester);
      await chooseReason(tester, DeletionReason.other);
      await enterVisible(tester, const Key('delete-reason-detail'), '가상의 이유');
      await settle(tester);
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tap(find.text('탈퇴 사유'));
      await settle(tester);

      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('기타 이유의 글자 수는 보안 규칙과 같은 단위로 세어 보여 주고, 넘으면 탈퇴하기를 끈다', (
      tester,
    ) async {
      await pumpSettings(tester, FakeLedgerRepository([shared]));
      await openDeleteAccount(tester);
      await chooseReason(tester, DeletionReason.other);
      await tapVisible(tester, const Key('delete-agree'));

      // 이모지는 한 개가 두 자다(UTF-16). 250개는 딱 500자다.
      await enterVisible(tester, const Key('delete-reason-detail'), '😀' * 250);
      await settle(tester);
      expect(find.text('500/500'), findsOneWidget);
      expect(findSentence('500자까지 적을 수 있어요.'), findsNothing);
      expect(canConfirm(tester), isTrue);

      // 입력란이 자르지 않고, 넘친 것을 알리고 누를 수 없게 한다.
      await enterVisible(tester, const Key('delete-reason-detail'), '😀' * 251);
      await settle(tester);
      expect(find.text('502/500'), findsOneWidget);
      expect(findSentence('500자까지 적을 수 있어요.'), findsOneWidget);
      expect(canConfirm(tester), isFalse);
    });

    testWidgets('탈퇴하는 동안에는 가계부에서 다 나가도 시작 화면으로 옮기지 않는다', (tester) async {
      final hold = Completer<void>();
      final auth = FakeAuthRepository(signedIn: me)..holdDelete = hold.future;
      await pumpSettings(tester, FakeLedgerRepository([solo]), auth: auth);
      await openDeleteAccount(tester);

      await confirmDeleteAccount(tester);
      await settleRoute(tester);

      // 가계부에서는 나갔고 계정을 지우는 중이다.
      expect(find.byType(LedgerStartScreen), findsNothing);
      expect(find.byType(DeleteAccountScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('delete-account-confirm')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      // 지우는 동안에는 뒤로 가지 않는다. 머리말은 목록 맨 위라 거기까지 올라가서 누른다.
      await tester.scrollUntilVisible(
        find.byKey(const Key('sub-page-back')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      await tester.tap(find.byKey(const Key('sub-page-back')));
      await settleRoute(tester);
      expect(find.byType(DeleteAccountScreen), findsOneWidget);

      hold.complete();
      await settleRoute(tester);
      expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
    });

    testWidgets('탈퇴하는 동안 설정 첫 화면에 돌아와도 로그아웃·회원 탈퇴를 누를 수 없다', (tester) async {
      // 다시 로그인 중처럼 아직 가계부가 남아 있는데 탈퇴 중인 때를, 탈퇴 중 표시를 직접 켜서 만든다.
      final auth = FakeAuthRepository(signedIn: me);
      await pumpSettings(tester, FakeLedgerRepository([shared]), auth: auth);
      ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      ).read(deletingAccountProvider.notifier).start();
      await settle(tester);

      await tapVisible(tester, const Key('sign-out'));
      expect(auth.signOutCalls, 0);
      await tapVisible(tester, const Key('open-delete-account'));
      await settleRoute(tester);
      expect(find.byType(DeleteAccountScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('가계부에서 나간 뒤 계정을 지우지 못하면 알리고 시작 화면으로 간다', (tester) async {
      final auth = FakeAuthRepository(signedIn: me)..failNextDelete = true;
      await pumpSettings(tester, FakeLedgerRepository([solo]), auth: auth);
      await openDeleteAccount(tester);

      await confirmDeleteAccount(tester);
      await settleRoute(tester);

      expect(findSentence('탈퇴하지 못했어요.\n잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.byType(LedgerStartScreen), findsOneWidget);
    });

    testWidgets('다시 로그인을 취소하면 회원 탈퇴 페이지에 그대로 있다', (tester) async {
      final auth = FakeAuthRepository(signedIn: me)..cancelNextReauth = true;
      final ledgers = FakeLedgerRepository([shared]);
      final feedback = FakeDeletionFeedbackRepository();
      await pumpSettings(
        tester,
        ledgers,
        auth: auth,
        deletionFeedback: feedback,
      );
      await openDeleteAccount(tester);

      await confirmDeleteAccount(tester);
      await settleRoute(tester);

      expect(ledgers.leaves, isEmpty);
      expect(auth.deleteCalls, 0);
      expect(feedback.saved, isEmpty);
      expect(find.byType(DeleteAccountScreen), findsOneWidget);
      expect(find.byKey(const Key('account-failure')), findsNothing);
      // 고른 것은 그대로라 바로 다시 누를 수 있다.
      expect(canConfirm(tester), isTrue);
    });

    testWidgets('다른 계정으로 다시 로그인하면 알리고 회원 탈퇴 페이지에 남는다', (tester) async {
      final auth = FakeAuthRepository(signedIn: me)
        ..wrongAccountOnReauth = true;
      await pumpSettings(tester, FakeLedgerRepository([shared]), auth: auth);
      await openDeleteAccount(tester);

      await confirmDeleteAccount(tester);

      expect(
        findSentence('지금 계정과 다른 계정으로 로그인했어요.\n탈퇴할 계정으로 다시 시도해 주세요.'),
        findsOneWidget,
      );
      expect(find.byType(DeleteAccountScreen), findsOneWidget);
    });

    testWidgets('가계부가 없으면 시작 화면의 설정에서 회원 탈퇴 페이지를 열어 탈퇴한다', (tester) async {
      final auth = FakeAuthRepository(signedIn: me);
      final feedback = FakeDeletionFeedbackRepository();
      await pumpApp(
        tester,
        auth: auth,
        ledgers: FakeLedgerRepository(),
        deletionFeedback: feedback,
      );
      await saveNickname(tester);

      await tapVisible(tester, const Key('start-settings'));
      await settleRoute(tester);
      expect(find.byType(StartSettingsScreen), findsOneWidget);
      await openDeleteAccount(tester);
      expect(find.byType(DeleteAccountScreen), findsOneWidget);
      await confirmDeleteAccount(tester);
      await settleRoute(tester);

      expect(auth.deleteCalls, 1);
      expect(feedback.saved, [
        const DeletionFeedback(reason: DeletionReason.rarelyUsed),
      ]);
      expect(find.byKey(const Key('sign-in-google')), findsOneWidget);
    });
  });
}
