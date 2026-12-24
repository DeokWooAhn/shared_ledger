import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/name_problem.dart';
import 'package:shared_ledger/feature/auth/nickname_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');

void main() {
  test('저장하면 표시 이름을 바꾸고 이번 로그인에서 정한 닉네임을 적는다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final container = createContainer(auth: auth);
    await loadSignedInUser(container);
    final states = recordStates(container, nicknameNotifierProvider);
    expect(container.read(nicknameSessionProvider).nickname, isNull);

    await container.read(nicknameNotifierProvider.notifier).save(' 하늘 ');

    expect(auth.displayNames, ['하늘']);
    expect(states, [const NicknameState(saving: true), const NicknameState()]);
    expect(container.read(nicknameSessionProvider).nickname, '하늘');
  });

  test('비었거나 10자를 넘으면 저장하지 않고 입력란 문제로 알린다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final container = createContainer(auth: auth);
    await loadSignedInUser(container);
    recordStates(container, nicknameNotifierProvider);
    final notifier = container.read(nicknameNotifierProvider.notifier);

    await notifier.save('   ');
    expect(
      container.read(nicknameNotifierProvider),
      const NicknameState(problem: NameProblem.missing),
    );

    await notifier.save('가' * 11);
    expect(
      container.read(nicknameNotifierProvider),
      const NicknameState(problem: NameProblem.tooLong),
    );

    notifier.nameEdited();
    expect(container.read(nicknameNotifierProvider), const NicknameState());
    expect(auth.displayNames, isEmpty);
    expect(container.read(nicknameSessionProvider).nickname, isNull);
  });

  test('저장하지 못하면 스낵바로 알릴 실패를 켜고, 알린 뒤 끈다', () async {
    final auth = FakeAuthRepository(signedIn: me)..failNextDisplayName = true;
    final container = createContainer(auth: auth);
    await loadSignedInUser(container);
    recordStates(container, nicknameNotifierProvider);
    final notifier = container.read(nicknameNotifierProvider.notifier);

    await notifier.save('하늘');
    expect(
      container.read(nicknameNotifierProvider),
      const NicknameState(failure: NicknameFailure.save),
    );
    expect(container.read(nicknameSessionProvider).nickname, isNull);

    notifier.failureShown();
    expect(container.read(nicknameNotifierProvider), const NicknameState());
  });

  test('로그인한 사람이 바뀌면 정한 닉네임과 가계부를 가졌던 기록이 처음으로 돌아간다', () async {
    final auth = FakeAuthRepository(signedIn: me)
      ..signInAs = const AuthUser(uid: 'other');
    final container = createContainer(
      auth: auth,
      ledgers: FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]),
    );
    await loadSignedInUser(container);
    container.listen(nicknameSessionProvider, (_, _) {});
    await container.read(myLedgersProvider.future);
    recordStates(container, nicknameNotifierProvider);

    await container.read(nicknameNotifierProvider.notifier).save('하늘');
    expect(
      container.read(nicknameSessionProvider),
      const NicknameSession(nickname: '하늘', hadLedger: true),
    );

    await auth.signOut();
    await auth.signInWithGoogle();
    await pumpEventQueue();

    expect(container.read(authUserProvider).value?.uid, 'other');
    expect(container.read(nicknameSessionProvider), const NicknameSession());
  });

  test('이번 로그인에서 가계부를 가졌으면 그 뒤 모두 나가도 가졌던 기록이 남는다', () async {
    final ledgers = FakeLedgerRepository([
      const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
    ]);
    final container = createContainer(
      auth: FakeAuthRepository(signedIn: me),
      ledgers: ledgers,
    );
    await loadSignedInUser(container);
    container.listen(nicknameSessionProvider, (_, _) {});
    await container.read(myLedgersProvider.future);
    expect(container.read(nicknameSessionProvider).hadLedger, isTrue);

    await ledgers.leave(ledgerId: 'l1', uid: 'me');
    await pumpEventQueue();

    expect(container.read(myLedgersProvider).value, isEmpty);
    expect(container.read(nicknameSessionProvider).hadLedger, isTrue);
  });

  group('회원가입 취소', () {
    /// 로그인 상태와 내 가계부 목록을 받아 두고 닉네임 화면 상태를 기록한다.
    Future<(ProviderContainer, List<NicknameState>)> prepare(
      FakeAuthRepository auth, {
      FakeLedgerRepository? ledgers,
      FakeNotificationsRepository? notifications,
    }) async {
      final container = createContainer(
        auth: auth,
        ledgers: ledgers,
        notifications: notifications,
      );
      await loadSignedInUser(container);
      container.listen(myLedgersProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      return (container, recordStates(container, nicknameNotifierProvider));
    }

    test('취소하면 계정을 지워 로그아웃된다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final (container, states) = await prepare(auth);

      await container.read(nicknameNotifierProvider.notifier).cancelSignUp();
      await pumpEventQueue();

      expect(auth.recentDeleteCalls, 1);
      expect(auth.reauthCalls, 0);
      expect(container.read(authUserProvider).value, isNull);
      expect(states, [
        const NicknameState(cancelling: true),
        const NicknameState(),
      ]);
    });

    test('가계부가 있으면 아무것도 하지 않는다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final (container, states) = await prepare(
        auth,
        ledgers: FakeLedgerRepository([
          const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
        ]),
      );

      await container.read(nicknameNotifierProvider.notifier).cancelSignUp();

      expect((auth.recentDeleteCalls, auth.reauthCalls), (0, 0));
      expect(states, isEmpty);
      expect(container.read(authUserProvider).value, me);
    });

    test('다시 로그인을 취소하면 조용히 원래대로 둔다', () async {
      final auth = FakeAuthRepository(signedIn: me)
        ..needsReauthToDelete = true
        ..cancelNextReauth = true;
      final (container, states) = await prepare(auth);

      await container.read(nicknameNotifierProvider.notifier).cancelSignUp();

      expect(states, [
        const NicknameState(cancelling: true),
        const NicknameState(),
      ]);
      expect(container.read(authUserProvider).value, me);
    });

    test('지우지 못하면 스낵바로 알릴 실패를 켜고, 알린 뒤 끈다', () async {
      final auth = FakeAuthRepository(signedIn: me)..failNextDelete = true;
      final (container, _) = await prepare(auth);
      final notifier = container.read(nicknameNotifierProvider.notifier);

      await notifier.cancelSignUp();
      expect(
        container.read(nicknameNotifierProvider),
        const NicknameState(failure: NicknameFailure.cancel),
      );
      expect(container.read(authUserProvider).value, me);

      notifier.failureShown();
      expect(container.read(nicknameNotifierProvider), const NicknameState());
    });

    test('알림 내역을 지우지 못하면 계정을 지우지 않고 실패를 켠다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final (container, _) = await prepare(
        auth,
        notifications: FakeNotificationsRepository()..online = false,
      );

      await container.read(nicknameNotifierProvider.notifier).cancelSignUp();

      expect(
        container.read(nicknameNotifierProvider),
        const NicknameState(failure: NicknameFailure.cancel),
      );
      expect(auth.recentDeleteCalls, 0);
      expect(container.read(authUserProvider).value, me);
    });

    test('다른 계정으로 다시 로그인하면 처음 계정으로 다시 하라는 실패를 켠다', () async {
      final auth = FakeAuthRepository(signedIn: me)
        ..needsReauthToDelete = true
        ..wrongAccountOnReauth = true;
      final (container, _) = await prepare(auth);

      await container.read(nicknameNotifierProvider.notifier).cancelSignUp();

      expect(
        container.read(nicknameNotifierProvider),
        const NicknameState(failure: NicknameFailure.cancelWrongAccount),
      );
      expect(auth.deleteCalls, 0);
    });

    test('취소하는 중에 두 번 눌러도 한 번만 지운다', () async {
      final auth = FakeAuthRepository(signedIn: me);
      final (container, _) = await prepare(auth);
      final notifier = container.read(nicknameNotifierProvider.notifier);

      await Future.wait([notifier.cancelSignUp(), notifier.cancelSignUp()]);

      expect(auth.recentDeleteCalls, 1);
    });
  });

  test('가계부 없이 로그인했으면 가계부를 가졌던 기록이 없다', () async {
    final container = createContainer(auth: FakeAuthRepository(signedIn: me));
    await loadSignedInUser(container);
    container.listen(nicknameSessionProvider, (_, _) {});
    await container.read(myLedgersProvider.future);
    await pumpEventQueue();

    expect(container.read(nicknameSessionProvider), const NicknameSession());
  });
}
