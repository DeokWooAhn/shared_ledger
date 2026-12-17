import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/name_problem.dart';
import 'package:shared_ledger/domain/repository/auth_repository.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';
import 'package:shared_ledger/domain/usecase/auth/auth_use_cases.dart';

import '../../../../testing/fakes.dart';

const me = AuthUser(uid: 'me');

void main() {
  test('로그인 상태를 지켜보다가 로그아웃하면 null을 받는다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final useCases = AuthUseCases(
      auth,
      FakeLedgerRepository(),
      FakePushRepository(),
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
    test('이 기기 알림 토큰을 없앤 뒤 로그아웃한다', () async {
      // 같은 기기로 다른 사람이 로그인하면 앞사람의 알림이 가지 않게 한다.
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository();
      final useCases = AuthUseCases(auth, FakeLedgerRepository(), push);

      await useCases.signOut();

      expect((push.forgets, auth.signOutCalls), (1, 1));
      expect(push.deviceToken, isNot('device-token-1'));
    });

    test('연결이 없어 알림 토큰을 못 없애도 로그아웃은 한다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository()..online = false;

      await AuthUseCases(auth, FakeLedgerRepository(), push).signOut();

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
      final useCases = AuthUseCases(auth, ledgers, FakePushRepository());

      final deleted = await useCases.deleteAccount(
        uid: 'me',
        ledgerIds: ['solo', 'shared', 'invited'],
      );

      expect(deleted, isTrue);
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

    test('다시 로그인을 취소하면 가계부에서 나가지도, 계정을 지우지도 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me)..cancelNextReauth = true;
      final ledgers = FakeLedgerRepository([shared]);

      final deleted = await AuthUseCases(
        auth,
        ledgers,
        FakePushRepository(),
      ).deleteAccount(uid: 'me', ledgerIds: ['shared']);

      expect(deleted, isFalse);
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
        ).deleteAccount(uid: 'me', ledgerIds: ['shared']),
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

      final deleted = await AuthUseCases(
        auth,
        ledgers,
        FakePushRepository(),
      ).deleteAccount(uid: 'me', ledgerIds: ['gone', 'solo']);

      expect(deleted, isTrue);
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
      ).deleteAccount(uid: 'me', ledgerIds: ['solo']);

      expect(deleted, isTrue);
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
        ).deleteAccount(uid: 'me', ledgerIds: ['solo']),
        throwsA(isA<FakeFailure>()),
      );
      expect(push.tokensOf('me'), ['device-token-1']);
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
        ).deleteAccount(uid: 'me', ledgerIds: ['shared']),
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
  });

  group('회원가입 취소', () {
    test('이번 실행의 로그인으로 다시 로그인 없이 지우고, 그 전에 알림 토큰을 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final push = FakePushRepository()..seedTokens('me', ['device-token-1']);
      final useCases = AuthUseCases(auth, FakeLedgerRepository(), push);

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
        ).cancelSignUp(uid: 'me'),
        throwsA(isA<FakeFailure>()),
      );
      expect(auth.recentDeleteCalls, 0);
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
        ).updateDisplayName('하늘'),
        throwsA(isA<FakeFailure>()),
      );
      expect(auth.displayNames, isEmpty);
    });
  });
}
