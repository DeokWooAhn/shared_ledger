import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/app_notification.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/deletion_feedback.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/name_problem.dart';
import 'package:shared_ledger/domain/repository/auth_repository.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';
import 'package:shared_ledger/domain/usecase/auth/auth_use_cases.dart';
import 'package:shared_ledger/domain/usecase/auth/delete_account_use_case.dart';

import '../../../../testing/fakes.dart';

const me = AuthUser(uid: 'me');
const rarelyUsed = DeletionFeedback(reason: DeletionReason.rarelyUsed);

AppNotification notice(String id, {String ledgerId = 'solo'}) =>
    AppNotification(
      id: id,
      type: NotificationType.memberJoined,
      ledgerId: ledgerId,
      at: DateTime(2026, 10, 15),
    );

void main() {
  test('로그인 상태를 지켜보다가 로그아웃하면 null을 받는다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final useCases = AuthUseCases(
      auth,
      FakeLedgerRepository(),
      FakePushRepository(),
      FakeDeletionFeedbackRepository(),
      FakeNotificationsRepository(),
    );
    final users = <AuthUser?>[];
    final subscription = useCases.watchAuthUser().listen(users.add);
    addTearDown(subscription.cancel);
    await pumpEventQueue();

    await useCases.signOut();
    await pumpEventQueue();

    expect(users, [me, null]);
    expect(auth.signOutCalls, 1);
  });

  group('로그아웃', () {
    test('로그아웃하고 이 기기 알림 토큰을 없앤다', () async {
      // 같은 기기로 다른 사람이 로그인하면 앞사람의 알림이 가지 않게 한다.
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository();
      final useCases = AuthUseCases(
        auth,
        FakeLedgerRepository(),
        push,
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      );

      await useCases.signOut();

      expect((push.forgets, auth.signOutCalls), (1, 1));
      expect(push.deviceToken, isNot('device-token-1'));
    });

    test('로그아웃하는 사이 끝난 기기 등록의 토큰도 없앤다', () async {
      final push = FakePushRepository();
      final auth = _RegistersWhileSigningOut(push);

      await AuthUseCases(
        auth,
        FakeLedgerRepository(),
        push,
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      ).signOut();

      // 앞사람 목록에 남은 것은 없앤 토큰이라, 이 기기로 알림이 오지 않는다.
      expect(push.tokensOf('me'), hasLength(1));
      expect(push.tokensOf('me'), isNot(contains(push.deviceToken)));
    });

    test('로그아웃하지 못하면 이 기기 알림 토큰을 그대로 둔다', () async {
      final auth = FakeAuthRepository(signedIn: me)..failNextSignOut = true;
      final push = FakePushRepository();

      await expectLater(
        AuthUseCases(
          auth,
          FakeLedgerRepository(),
          push,
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).signOut(),
        throwsA(isA<FakeFailure>()),
      );
      expect(push.forgets, 0);
    });

    test('연결이 없어 알림 토큰을 못 없애도 로그아웃은 한다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository()..online = false;

      await AuthUseCases(
        auth,
        FakeLedgerRepository(),
        push,
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      ).signOut();

      expect((push.forgets, auth.signOutCalls), (0, 1));
      expect(await auth.authStateChanges().first, isNull);
    });
  });

  test('Google·Apple로 로그인하면 true이고, 로그인 창을 닫으면 false다', () async {
    final auth = FakeAuthRepository();
    final useCases = AuthUseCases(
      auth,
      FakeLedgerRepository(),
      FakePushRepository(),
      FakeDeletionFeedbackRepository(),
      FakeNotificationsRepository(),
    );

    expect(await useCases.signInWithGoogle(), isTrue);
    auth.cancelNextSignIn = true;
    expect(await useCases.signInWithApple(), isFalse);

    expect((auth.googleCalls, auth.appleCalls), (1, 1));
  });

  test('로그인 오류는 그대로 던진다(취소와 다르다)', () async {
    final useCases = AuthUseCases(
      FakeAuthRepository()..failNextSignIn = true,
      FakeLedgerRepository(),
      FakePushRepository(),
      FakeDeletionFeedbackRepository(),
      FakeNotificationsRepository(),
    );

    await expectLater(useCases.signInWithGoogle(), throwsA(isA<FakeFailure>()));
  });

  group('탈퇴', () {
    const solo = Ledger(id: 'solo', name: '혼자 가계부', ownerUid: 'me');
    const shared = Ledger(
      id: 'shared',
      name: '같이 가계부',
      ownerUid: 'me',
      roles: {'partner': MemberRole.editor},
    );
    const invited = Ledger(
      id: 'invited',
      name: '들어간 가계부',
      ownerUid: 'partner',
      roles: {'me': MemberRole.viewer},
    );

    test('다시 로그인한 뒤 내 가계부에서 모두 나가고 계정을 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final ledgers = FakeLedgerRepository([solo, shared, invited]);
      final useCases = AuthUseCases(
        auth,
        ledgers,
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      );

      final deleted = await useCases.deleteAccount(
        uid: 'me',
        ledgerIds: ['solo', 'shared', 'invited'],
        feedback: rarelyUsed,
      );

      expect(deleted, const AccountDeleted());
      expect((auth.reauthCalls, auth.deleteCalls), (1, 1));
      expect(ledgers.leaves.map((l) => l.ledgerId), [
        'solo',
        'shared',
        'invited',
      ]);
      // 혼자 쓰던 가계부는 없어지고, 같이 쓰던 가계부는 상대가 관리자로 이어 쓴다.
      final left = await ledgers.watchMyLedgers('partner').first;
      expect(left.map((l) => (l.id, l.ownerUid)), [
        ('shared', 'partner'),
        ('invited', 'partner'),
      ]);
      expect(await ledgers.watchMyLedgers('me').first, isEmpty);
      expect(await useCases.watchAuthUser().first, isNull);
    });

    test('시작할 때 받은 목록에 없던 내 가계부(그사이 다른 기기에서 만든 것)에서도 나간 뒤 계정을 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      // 탈퇴를 시작할 때는 solo만 알았고, 그사이 같은 계정으로 다른 기기에서 shared를 만들었다.
      final ledgers = FakeLedgerRepository([solo, shared]);

      final deleted = await AuthUseCases(
        auth,
        ledgers,
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed);

      expect(deleted, const AccountDeleted());
      expect(ledgers.leaves.map((l) => l.ledgerId), ['solo', 'shared']);
      // 지워진 계정이 유일한 관리자로 남은 가계부가 없다.
      expect(await ledgers.watchMyLedgers('me').first, isEmpty);
      expect(auth.deleteCalls, 1);
    });

    test('그사이 들어간 가계부가 기기 캐시에 아직 없어도 서버 목록으로 찾아 나간다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      // 서버에는 shared가 있지만 이 기기는 아직 받지 못했다.
      final ledgers = FakeLedgerRepository([solo, shared])
        ..cachedLedgers = const [];

      final deleted = await AuthUseCases(
        auth,
        ledgers,
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed);

      expect(deleted, const AccountDeleted());
      expect(ledgers.leaves.map((l) => l.ledgerId), ['solo', 'shared']);
      // 지워진 계정이 구성원이나 관리자로 남은 가계부가 없다.
      expect(await ledgers.fetchMyLedgers('me'), isEmpty);
      expect(auth.deleteCalls, 1);
    });

    test(
      '서버에서 가계부 목록을 확인하지 못하면 계정을 지우지 않고, 다시 시도하면 사유를 한 번만 남기고 탈퇴한다',
      () async {
        final auth = FakeAuthRepository(signedIn: me);
        final ledgers = FakeLedgerRepository([solo, shared])
          ..cachedLedgers = const []
          ..failNextFetch = true;
        final feedback = FakeDeletionFeedbackRepository();
        final useCases = AuthUseCases(
          auth,
          ledgers,
          FakePushRepository(),
          feedback,
          FakeNotificationsRepository(),
        );
        Future<DeleteAccountResult> delete() => useCases.deleteAccount(
          uid: 'me',
          ledgerIds: ['solo'],
          feedback: rarelyUsed,
        );

        await expectLater(
          delete(),
          throwsA(
            isA<SettingsWriteException>().having(
              (e) => e.reason,
              'reason',
              SettingsWriteFailure.offline,
            ),
          ),
        );
        expect(ledgers.leaves.map((l) => l.ledgerId), ['solo']);
        expect(feedback.saved, isEmpty);
        expect(auth.deleteCalls, 0);

        expect(await delete(), const AccountDeleted());
        expect(ledgers.leaves.map((l) => l.ledgerId), ['solo', 'shared']);
        expect(feedback.saved, [rarelyUsed]);
        expect(auth.deleteCalls, 1);
      },
    );

    test('서버에서 가계부 목록을 확인하지 못하면 알림 토큰을 지우지 않는다(계정을 계속 쓸 수 있다)', () async {
      final push = FakePushRepository()
        ..seedTokens('me', ['device-token-1', 'other-phone']);

      await expectLater(
        AuthUseCases(
          FakeAuthRepository(signedIn: me),
          FakeLedgerRepository([solo])..failNextFetch = true,
          push,
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed),
        throwsA(isA<SettingsWriteException>()),
      );

      expect(push.tokensOf('me'), ['device-token-1', 'other-phone']);
      expect(push.forgets, 0);
    });

    test('다시 로그인을 취소하면 가계부에서 나가지도, 계정을 지우지도 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me)..cancelNextReauth = true;
      final ledgers = FakeLedgerRepository([shared]);

      final deleted = await AuthUseCases(
        auth,
        ledgers,
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      ).deleteAccount(uid: 'me', ledgerIds: ['shared'], feedback: rarelyUsed);

      expect(deleted, const ReauthCancelled());
      expect(ledgers.leaves, isEmpty);
      expect(auth.deleteCalls, 0);
    });

    test('다른 계정으로 다시 로그인하면 아무것도 바꾸지 않고 실패한다', () async {
      final auth = FakeAuthRepository(signedIn: me)
        ..wrongAccountOnReauth = true;
      final ledgers = FakeLedgerRepository([shared]);

      await expectLater(
        AuthUseCases(
          auth,
          ledgers,
          FakePushRepository(),
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).deleteAccount(uid: 'me', ledgerIds: ['shared'], feedback: rarelyUsed),
        throwsA(
          isA<AccountDeletionException>().having(
            (e) => e.reason,
            'reason',
            AccountDeletionFailure.wrongAccount,
          ),
        ),
      );
      expect(ledgers.leaves, isEmpty);
      expect(auth.deleteCalls, 0);
    });

    test('그사이 이미 나간 가계부는 건너뛰고 탈퇴한다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final ledgers = FakeLedgerRepository([solo]);

      final deleted =
          await AuthUseCases(
            auth,
            ledgers,
            FakePushRepository(),
            FakeDeletionFeedbackRepository(),
            FakeNotificationsRepository(),
          ).deleteAccount(
            uid: 'me',
            ledgerIds: ['gone', 'solo'],
            feedback: rarelyUsed,
          );

      expect(deleted, const AccountDeleted());
      expect(ledgers.leaves.map((l) => l.ledgerId), ['solo']);
      expect(auth.deleteCalls, 1);
    });

    test('계정을 지우기 전에 내 알림 토큰 목록을 지우고 이 기기 토큰을 없앤다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository()
        ..seedTokens('me', ['device-token-1', 'other-phone']);

      final deleted = await AuthUseCases(
        auth,
        FakeLedgerRepository([solo]),
        push,
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed);

      expect(deleted, const AccountDeleted());
      expect(push.hasTokenDoc('me'), isFalse);
      expect((push.forgets, auth.deleteCalls), (1, 1));
    });

    test('알림 토큰 목록을 지우지 못하면 계정을 지우지 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository()
        ..seedTokens('me', ['device-token-1'])
        ..online = false;

      await expectLater(
        AuthUseCases(
          auth,
          FakeLedgerRepository([solo]),
          push,
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed),
        throwsA(isA<FakeFailure>()),
      );
      expect(push.tokensOf('me'), ['device-token-1']);
      expect(auth.deleteCalls, 0);
    });

    test('내 알림 내역만 모두 지운 뒤 계정을 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final notifications = FakeNotificationsRepository({
        'me': [notice('mine')],
        'you': [notice('yours')],
      });

      final deleted = await AuthUseCases(
        auth,
        FakeLedgerRepository([solo]),
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        notifications,
      ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed);

      expect(deleted, const AccountDeleted());
      expect(notifications.notificationsOf('me'), isEmpty);
      expect(notifications.notificationsOf('you'), hasLength(1));
      expect(auth.deleteCalls, 1);
      expect(notifications.deletes, 1);
    });

    test('그사이 들어간 가계부에서도 나간 다음 알림 내역을 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final ledgers = FakeLedgerRepository([solo, shared]);
      final notifications = FakeNotificationsRepository({
        'me': [notice('mine')],
      });
      final push = FakePushRepository()
        ..afterNextForget = () =>
            notifications.put('me', [notice('late', ledgerId: 'shared')]);

      final deleted = await AuthUseCases(
        auth,
        ledgers,
        push,
        FakeDeletionFeedbackRepository(),
        notifications,
      ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed);

      expect(deleted, const AccountDeleted());
      expect(ledgers.leaves.map((l) => l.ledgerId), ['solo', 'shared']);
      expect(notifications.notificationsOf('me'), isEmpty);
      expect(auth.deleteCalls, 1);
    });

    test('그사이 들어갔다가 다른 기기에서 이미 나간 가계부의 알림도 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final notifications = FakeNotificationsRepository();
      // 다시 읽은 목록에는 shared가 없지만, 들어가 있는 동안 받은 알림은 남아 있다.
      final push = FakePushRepository()
        ..afterNextForget = () =>
            notifications.put('me', [notice('late', ledgerId: 'shared')]);

      final deleted = await AuthUseCases(
        auth,
        FakeLedgerRepository([solo]),
        push,
        FakeDeletionFeedbackRepository(),
        notifications,
      ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed);

      expect(deleted, const AccountDeleted());
      expect(notifications.notificationsOf('me'), isEmpty);
    });

    test('알림 내역을 지우지 못하면, 나가기는 했어도 사유를 남기거나 계정을 지우지 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final ledgers = FakeLedgerRepository([solo, shared]);
      final feedback = FakeDeletionFeedbackRepository();
      final notifications = FakeNotificationsRepository({
        'me': [notice('mine')],
      })..online = false;

      await expectLater(
        AuthUseCases(
          auth,
          ledgers,
          FakePushRepository(),
          feedback,
          notifications,
        ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed),
        throwsA(isA<FakeFailure>()),
      );
      // 나간 뒤에 지워야 그 가계부의 새 알림이 더 생기지 않는다.
      expect(ledgers.leaves.map((l) => l.ledgerId), ['solo', 'shared']);
      expect(notifications.notificationsOf('me'), hasLength(1));
      // 다시 시도할 때 사유가 두 번 쌓이지 않는다.
      expect(feedback.saved, isEmpty);
      expect(auth.deleteCalls, 0);
    });

    test('연결이 없어 나가지 못하면 계정을 지우지 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final ledgers = FakeLedgerRepository([shared])..offline = true;

      await expectLater(
        AuthUseCases(
          auth,
          ledgers,
          FakePushRepository(),
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).deleteAccount(uid: 'me', ledgerIds: ['shared'], feedback: rarelyUsed),
        throwsA(
          isA<SettingsWriteException>().having(
            (e) => e.reason,
            'reason',
            SettingsWriteFailure.offline,
          ),
        ),
      );
      expect(auth.deleteCalls, 0);
      expect(await auth.authStateChanges().first, me);
    });

    group('탈퇴 사유', () {
      test('토큰을 정리한 뒤, 계정을 지우기 전에 사유를 남긴다', () async {
        final hold = Completer<void>();
        final auth = FakeAuthRepository(signedIn: me)..holdDelete = hold.future;
        final push = FakePushRepository()..seedTokens('me', ['device-token-1']);
        final feedback = FakeDeletionFeedbackRepository();
        const other = DeletionFeedback(
          reason: DeletionReason.other,
          detail: '가상의 이유',
        );

        final deleting = AuthUseCases(
          auth,
          FakeLedgerRepository([solo]),
          push,
          feedback,
          FakeNotificationsRepository(),
        ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: other);
        await pumpEventQueue();

        // 계정 지우기를 붙잡아 둔 동안 이미 사유가 남아 있다(계정을 지운 뒤에는 쓸 권한이 없다).
        expect(feedback.saved, [other]);
        expect(push.hasTokenDoc('me'), isFalse);
        expect(await auth.authStateChanges().first, me);

        hold.complete();
        expect(await deleting, const AccountDeleted());
        expect(auth.deleteCalls, 1);
      });

      test('사유를 남기지 못해도 탈퇴한다', () async {
        final auth = FakeAuthRepository(signedIn: me);
        final feedback = FakeDeletionFeedbackRepository()..failNextSave = true;

        final deleted = await AuthUseCases(
          auth,
          FakeLedgerRepository([solo]),
          FakePushRepository(),
          feedback,
          FakeNotificationsRepository(),
        ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: rarelyUsed);

        expect(deleted, const AccountDeleted());
        expect(feedback.saved, isEmpty);
        expect(auth.deleteCalls, 1);
        expect(await auth.authStateChanges().first, isNull);
      });

      test('다시 로그인을 취소하면 사유도 남기지 않는다', () async {
        final auth = FakeAuthRepository(signedIn: me)..cancelNextReauth = true;
        final ledgers = FakeLedgerRepository([shared]);
        final feedback = FakeDeletionFeedbackRepository();

        final deleted = await AuthUseCases(
          auth,
          ledgers,
          FakePushRepository(),
          feedback,
          FakeNotificationsRepository(),
        ).deleteAccount(uid: 'me', ledgerIds: ['shared'], feedback: rarelyUsed);

        expect(deleted, const ReauthCancelled());
        expect(feedback.saved, isEmpty);
        expect(ledgers.leaves, isEmpty);
        expect(auth.deleteCalls, 0);
      });

      test('가계부에서 나가지 못하면 사유를 남기지 않는다(다시 시도할 때 두 번 쌓이지 않게)', () async {
        final auth = FakeAuthRepository(signedIn: me);
        final feedback = FakeDeletionFeedbackRepository();

        await expectLater(
          AuthUseCases(
            auth,
            FakeLedgerRepository([shared])..offline = true,
            FakePushRepository(),
            feedback,
            FakeNotificationsRepository(),
          ).deleteAccount(
            uid: 'me',
            ledgerIds: ['shared'],
            feedback: rarelyUsed,
          ),
          throwsA(isA<SettingsWriteException>()),
        );
        expect(feedback.saved, isEmpty);
        expect(auth.deleteCalls, 0);
      });

      test('사유에 문제가 있으면 다시 로그인도 하지 않고 그 문제를 돌려준다', () async {
        for (final (wrong, problem) in const [
          // 기타인데 이유가 없다.
          (
            DeletionFeedback(reason: DeletionReason.other),
            DeletionFeedbackProblem.missingDetail,
          ),
          (
            DeletionFeedback(reason: DeletionReason.other, detail: '  '),
            DeletionFeedbackProblem.missingDetail,
          ),
        ]) {
          final auth = FakeAuthRepository(signedIn: me);
          final ledgers = FakeLedgerRepository([solo]);
          final feedback = FakeDeletionFeedbackRepository();

          expect(
            await AuthUseCases(
              auth,
              ledgers,
              FakePushRepository(),
              feedback,
              FakeNotificationsRepository(),
            ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: wrong),
            FeedbackRejected(problem),
          );
          expect(auth.reauthCalls, 0);
          expect(ledgers.leaves, isEmpty);
          expect(feedback.saved, isEmpty);
        }
      });

      test('기타가 아닌 사유의 글은 버리고, 기타 글은 앞뒤 공백을 빼서 남긴다', () async {
        // 규칙이 받는 모양으로 다시 만들어 남긴다.
        for (final (given, saved) in const [
          (
            DeletionFeedback(reason: DeletionReason.hardToUse, detail: '가상'),
            DeletionFeedback(reason: DeletionReason.hardToUse),
          ),
          (
            DeletionFeedback(reason: DeletionReason.other, detail: ' 가상 '),
            DeletionFeedback(reason: DeletionReason.other, detail: '가상'),
          ),
        ]) {
          final feedback = FakeDeletionFeedbackRepository();

          expect(
            await AuthUseCases(
              FakeAuthRepository(signedIn: me),
              FakeLedgerRepository([solo]),
              FakePushRepository(),
              feedback,
              FakeNotificationsRepository(),
            ).deleteAccount(uid: 'me', ledgerIds: ['solo'], feedback: given),
            const AccountDeleted(),
          );
          expect(feedback.saved, [saved]);
        }
      });

      test('기타 사유 501자는 남기지 않고, 500자는 남긴다', () async {
        final feedback = FakeDeletionFeedbackRepository();
        AuthUseCases useCases() => AuthUseCases(
          FakeAuthRepository(signedIn: me),
          FakeLedgerRepository([solo]),
          FakePushRepository(),
          feedback,
          FakeNotificationsRepository(),
        );

        expect(
          await useCases().deleteAccount(
            uid: 'me',
            ledgerIds: ['solo'],
            feedback: DeletionFeedback(
              reason: DeletionReason.other,
              detail: '가' * 501,
            ),
          ),
          const FeedbackRejected(DeletionFeedbackProblem.detailTooLong),
        );
        final longest = DeletionFeedback(
          reason: DeletionReason.other,
          detail: '가' * 500,
        );
        expect(
          await useCases().deleteAccount(
            uid: 'me',
            ledgerIds: ['solo'],
            feedback: longest,
          ),
          const AccountDeleted(),
        );
        expect(feedback.saved, [longest]);
      });
    });
  });

  group('회원가입 취소', () {
    test('이번 실행의 로그인으로 다시 로그인 없이 지우고, 그 전에 알림 토큰을 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository()..seedTokens('me', ['device-token-1']);
      final useCases = AuthUseCases(
        auth,
        FakeLedgerRepository(),
        push,
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      );

      final cancelled = await useCases.cancelSignUp(uid: 'me');

      expect(cancelled, isTrue);
      expect(auth.recentDeleteCalls, 1);
      expect((auth.reauthCalls, auth.deleteCalls), (0, 0));
      expect(push.hasTokenDoc('me'), isFalse);
      expect(push.forgets, 1);
      expect(await useCases.watchAuthUser().first, isNull);
    });

    test('다시 로그인이 필요하면 한 번 더 로그인한 뒤 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me)..needsReauthToDelete = true;
      final useCases = AuthUseCases(
        auth,
        FakeLedgerRepository(),
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      );

      final cancelled = await useCases.cancelSignUp(uid: 'me');

      expect(cancelled, isTrue);
      expect(
        (auth.recentDeleteCalls, auth.reauthCalls, auth.deleteCalls),
        (1, 1, 1),
      );
      expect(await useCases.watchAuthUser().first, isNull);
    });

    test('다시 로그인을 취소하면 false이고 계정은 남는다', () async {
      final auth = FakeAuthRepository(signedIn: me)
        ..needsReauthToDelete = true
        ..cancelNextReauth = true;

      final cancelled = await AuthUseCases(
        auth,
        FakeLedgerRepository(),
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      ).cancelSignUp(uid: 'me');

      expect(cancelled, isFalse);
      expect(auth.deleteCalls, 0);
      expect(await auth.authStateChanges().first, me);
    });

    test('다른 계정으로 다시 로그인하면 계정을 지우지 않고 실패한다', () async {
      final auth = FakeAuthRepository(signedIn: me)
        ..needsReauthToDelete = true
        ..wrongAccountOnReauth = true;

      await expectLater(
        AuthUseCases(
          auth,
          FakeLedgerRepository(),
          FakePushRepository(),
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).cancelSignUp(uid: 'me'),
        throwsA(
          isA<AccountDeletionException>().having(
            (e) => e.reason,
            'reason',
            AccountDeletionFailure.wrongAccount,
          ),
        ),
      );
      expect(auth.deleteCalls, 0);
      expect(await auth.authStateChanges().first, me);
    });

    test('알림 토큰 목록을 지우지 못하면 계정을 지우지 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository()
        ..seedTokens('me', ['device-token-1'])
        ..online = false;

      await expectLater(
        AuthUseCases(
          auth,
          FakeLedgerRepository(),
          push,
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).cancelSignUp(uid: 'me'),
        throwsA(isA<FakeFailure>()),
      );
      expect(auth.recentDeleteCalls, 0);
      expect(await auth.authStateChanges().first, me);
    });

    test('계정을 지우기 전에 내 알림 내역만 모두 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final notifications = FakeNotificationsRepository({
        'me': [notice('mine')],
        'you': [notice('yours')],
      });

      final cancelled = await AuthUseCases(
        auth,
        FakeLedgerRepository(),
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        notifications,
      ).cancelSignUp(uid: 'me');

      expect(cancelled, isTrue);
      expect(notifications.notificationsOf('me'), isEmpty);
      expect(notifications.notificationsOf('you'), hasLength(1));
      expect(auth.recentDeleteCalls, 1);
    });

    test('알림 내역을 지우지 못하면 계정을 지우지 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final notifications = FakeNotificationsRepository({
        'me': [notice('mine')],
      })..online = false;

      await expectLater(
        AuthUseCases(
          auth,
          FakeLedgerRepository(),
          FakePushRepository(),
          FakeDeletionFeedbackRepository(),
          notifications,
        ).cancelSignUp(uid: 'me'),
        throwsA(isA<FakeFailure>()),
      );
      expect(notifications.notificationsOf('me'), hasLength(1));
      expect((auth.recentDeleteCalls, auth.deleteCalls), (0, 0));
      expect(await auth.authStateChanges().first, me);
    });
  });

  group('닉네임', () {
    test('앞뒤 공백을 빼고 표시 이름으로 저장하면, 로그인 상태가 새 이름으로 바뀐다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final useCases = AuthUseCases(
        auth,
        FakeLedgerRepository(),
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      );
      final users = <AuthUser?>[];
      final subscription = useCases.watchAuthUser().listen(users.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      final problem = await useCases.updateDisplayName(' 하늘 ');
      await pumpEventQueue();

      expect(problem, isNull);
      expect(auth.displayNames, ['하늘']);
      expect(users, [me, const AuthUser(uid: 'me', displayName: '하늘')]);
    });

    test('비었거나 10자를 넘으면 저장하지 않고 문제를 돌려준다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final useCases = AuthUseCases(
        auth,
        FakeLedgerRepository(),
        FakePushRepository(),
        FakeDeletionFeedbackRepository(),
        FakeNotificationsRepository(),
      );

      expect(await useCases.updateDisplayName('  '), NameProblem.missing);
      expect(await useCases.updateDisplayName('가' * 11), NameProblem.tooLong);
      expect(await useCases.updateDisplayName('가' * 10), isNull);
      expect(auth.displayNames, ['가' * 10]);
    });

    test('저장하지 못하면 저장소의 실패를 그대로 던진다', () async {
      final auth = FakeAuthRepository(signedIn: me)..failNextDisplayName = true;

      await expectLater(
        AuthUseCases(
          auth,
          FakeLedgerRepository(),
          FakePushRepository(),
          FakeDeletionFeedbackRepository(),
          FakeNotificationsRepository(),
        ).updateDisplayName('하늘'),
        throwsA(isA<FakeFailure>()),
      );
      expect(auth.displayNames, isEmpty);
    });
  });
}

/// 로그아웃이 끝나기 전에, 진행 중이던 기기 등록이 먼저 끝나는 로그인 저장소.
class _RegistersWhileSigningOut extends FakeAuthRepository {
  _RegistersWhileSigningOut(this._push) : super(signedIn: me);

  final FakePushRepository _push;

  @override
  Future<void> signOut() async {
    await _push.registerDevice('me');
    await super.signOut();
  }
}
