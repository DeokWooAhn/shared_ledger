import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/repository/ledger_repository.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/invite.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/feature/ledger/ledger_start_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');
const partnerLedger = Ledger(
  id: 'l-partner',
  name: '바다네 가계부',
  ownerUid: 'partner',
);

const november = YearMonth(2026, 11);

/// 참여는 됐지만 응답이 [answer]까지 오지 않는 가짜.
class _SlowJoinLedgerRepository extends FakeLedgerRepository {
  final answer = Completer<void>();

  @override
  Future<String> joinWithInvite({
    required String code,
    required String uid,
  }) async {
    final ledgerId = await super.joinWithInvite(code: code, uid: uid);
    await answer.future;
    return ledgerId;
  }
}

void main() {
  group('가계부 만들기', () {
    test('이름의 앞뒤 공백을 빼고 나를 관리자로 만든다', () async {
      final ledgers = FakeLedgerRepository();
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await loadSignedInUser(container);
      final states = recordStates(container, ledgerStartNotifierProvider);

      await container
          .read(ledgerStartNotifierProvider.notifier)
          .create(' 하늘바다 가계부 ', firstMonth: november);

      expect(ledgers.created, [
        (
          name: '하늘바다 가계부',
          ownerUid: 'me',
          ownerName: '나',
          firstMonth: november,
        ),
      ]);
      expect(states, [
        const LedgerStartState(pending: LedgerStartAction.create),
        const LedgerStartState(),
      ]);
    });

    test('이름표의 내 이름은 로그인 이름이고, 10자를 넘으면 자른다', () async {
      final ledgers = FakeLedgerRepository();
      final container = createContainer(
        auth: FakeAuthRepository(
          signedIn: const AuthUser(uid: 'me', displayName: ' 가나다라마바사아자차카 '),
        ),
        ledgers: ledgers,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);

      await container
          .read(ledgerStartNotifierProvider.notifier)
          .create('우리 가계부', firstMonth: november);

      expect(ledgers.created.single.ownerName, '가나다라마바사아자차');
    });

    test('표시 이름 변경이 아직 오지 않았어도 이번 로그인에서 정한 닉네임을 이름표의 내 이름으로 쓴다', () async {
      final ledgers = FakeLedgerRepository();
      final hold = Completer<void>();
      final auth = FakeAuthRepository(
        signedIn: const AuthUser(uid: 'me', displayName: '옛이름'),
      )..holdDisplayNameEvent = hold.future;
      final container = createContainer(auth: auth, ledgers: ledgers);
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);
      container.listen(nicknameSessionProvider, (_, _) {});

      // 닉네임 화면이 저장에 성공한 직후다. 로그인 사용자는 아직 예전 이름이다.
      await auth.updateDisplayName('구름');
      container.read(nicknameSessionProvider.notifier).chosen('구름');
      await container
          .read(ledgerStartNotifierProvider.notifier)
          .create('우리 가계부', firstMonth: november);

      expect(container.read(authUserProvider).value?.displayName, '옛이름');
      expect(ledgers.created.single.ownerName, '구름');
      hold.complete();
    });

    test('만들기에 실패하면 스낵바로 알릴 실패를 켜고, 알린 뒤 끈다', () async {
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository()..failNextCreate = true,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);
      final notifier = container.read(ledgerStartNotifierProvider.notifier);

      await notifier.create('우리 가계부', firstMonth: november);
      expect(
        container.read(ledgerStartNotifierProvider).failure,
        LedgerStartFailure.create,
      );

      notifier.failureShown();
      expect(
        container.read(ledgerStartNotifierProvider),
        const LedgerStartState(),
      );
    });

    test('한 달의 시작일이 범위 밖이면 만들지 않고 만들기 실패로 알린다', () async {
      final ledgers = FakeLedgerRepository();
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await loadSignedInUser(container);
      final states = recordStates(container, ledgerStartNotifierProvider);

      await container
          .read(ledgerStartNotifierProvider.notifier)
          .create('우리 가계부', firstMonth: november, monthStartDay: 29);

      expect(ledgers.created, isEmpty);
      expect(states, [
        const LedgerStartState(pending: LedgerStartAction.create),
        const LedgerStartState(failure: LedgerStartFailure.create),
      ]);
    });
  });

  group('초대 코드로 참여', () {
    test('모양이 다르면 서버에 묻지 않고 입력란 문제로 알린다', () async {
      final ledgers = FakeLedgerRepository();
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);

      await container.read(ledgerStartNotifierProvider.notifier).join('abc');

      expect(ledgers.joins, isEmpty);
      expect(
        container.read(ledgerStartNotifierProvider),
        const LedgerStartState(codeProblem: InviteCodeProblem.malformed),
      );
    });

    test('정리한 코드로 참여한다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);

      await container
          .read(ledgerStartNotifierProvider.notifier)
          .join('abcd-efgh 23');

      expect(ledgers.joins, [(code: 'ABCDEFGH23', uid: 'me')]);
      expect(
        container.read(ledgerStartNotifierProvider),
        const LedgerStartState(),
      );
    });

    test('들어가면 내 이름표를 닉네임 화면에서 정한 표시 이름으로 바꾼다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );
      final settings = FakeSettingsRepository();
      final container = createContainer(
        auth: FakeAuthRepository(
          signedIn: const AuthUser(uid: 'me', displayName: '하늘'),
        ),
        ledgers: ledgers,
        settings: settings,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);

      await container
          .read(ledgerStartNotifierProvider.notifier)
          .join('ABCDEFGH23');

      expect(settings.renamedMembers, [
        (
          ledgerId: partnerLedger.id,
          slot: MemberSlot.partner,
          name: '하늘',
          uid: 'me',
        ),
      ]);
      expect(
        container.read(ledgerStartNotifierProvider),
        const LedgerStartState(),
      );
    });

    test('표시 이름 변경이 아직 오지 않았어도 이번 로그인에서 정한 닉네임으로 이름표를 바꾼다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );
      final settings = FakeSettingsRepository();
      final hold = Completer<void>();
      final auth = FakeAuthRepository(
        signedIn: const AuthUser(uid: 'me', displayName: '옛이름'),
      )..holdDisplayNameEvent = hold.future;
      final container = createContainer(
        auth: auth,
        ledgers: ledgers,
        settings: settings,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);
      container.listen(nicknameSessionProvider, (_, _) {});

      // 닉네임 화면이 저장에 성공한 직후다. 로그인 사용자는 아직 예전 이름이다.
      await auth.updateDisplayName('구름');
      container.read(nicknameSessionProvider.notifier).chosen('구름');
      await container
          .read(ledgerStartNotifierProvider.notifier)
          .join('ABCDEFGH23');

      expect(container.read(authUserProvider).value?.displayName, '옛이름');
      expect(settings.renamedMembers.single.name, '구름');
      hold.complete();
    });

    test('참여 실패 이유를 입력란 문제로 바꾸고, 같은 코드로 다시 누르면 바로 다시 시도한다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        )
        ..nextJoinFailure = JoinFailure.expired;
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);
      final notifier = container.read(ledgerStartNotifierProvider.notifier);

      await notifier.join('ABCDEFGH23');
      expect(
        container.read(ledgerStartNotifierProvider).codeProblem,
        InviteCodeProblem.expired,
      );

      await notifier.join('ABCDEFGH23');
      expect(ledgers.joins, hasLength(2));
      expect(container.read(ledgerStartNotifierProvider).codeProblem, isNull);
    });

    group('들어온 뒤 알림', () {
      /// [push] 기기로 참여를 마친 컨테이너.
      Future<(ProviderContainer, FakeLedgerRepository)> join(
        FakePushRepository push, {
        JoinFailure? failure,
      }) async {
        final ledgers = FakeLedgerRepository()
          ..joinable['ABCDEFGH23'] = (
            ledger: partnerLedger,
            role: MemberRole.editor,
          )
          ..nextJoinFailure = failure;
        final container = createContainer(
          auth: FakeAuthRepository(signedIn: me),
          ledgers: ledgers,
          push: push,
        );
        await loadSignedInUser(container);
        recordStates(container, ledgerStartNotifierProvider);
        await container
            .read(ledgerStartNotifierProvider.notifier)
            .join('ABCDEFGH23');
        return (container, ledgers);
      }

      test('들어오면 알림 권한을 묻고 이 기기를 등록한다', () async {
        final push = FakePushRepository();

        await join(push);

        expect(push.asks, 1);
        expect(push.tokensOf('me'), ['device-token-1']);
      });

      test('목록이 먼저 바뀌어 입장 화면이 사라졌어도 묻고 등록한다', () async {
        final push = FakePushRepository();
        final ledgers = _SlowJoinLedgerRepository()
          ..joinable['ABCDEFGH23'] = (
            ledger: partnerLedger,
            role: MemberRole.editor,
          );
        final container = createContainer(
          auth: FakeAuthRepository(signedIn: me),
          ledgers: ledgers,
          push: push,
        );
        await loadSignedInUser(container);
        final screen = container.listen(ledgerStartNotifierProvider, (_, _) {});
        final joining = container
            .read(ledgerStartNotifierProvider.notifier)
            .join('ABCDEFGH23');

        // 참여 응답이 오기 전에 홈으로 옮겨져 입장 화면이 사라진다.
        screen.close();
        await pumpEventQueue();
        ledgers.answer.complete();
        await joining;

        expect(push.asks, 1);
        expect(push.tokensOf('me'), ['device-token-1']);
      });

      test('허락하지 않거나 등록하지 못해도 참여는 그대로이고 실패로 알리지 않는다', () async {
        for (final push in [
          FakePushRepository(grants: false),
          FakePushRepository()..online = false,
        ]) {
          final (container, ledgers) = await join(push);

          expect(ledgers.joins, hasLength(1));
          expect(push.hasTokenDoc('me'), isFalse);
          expect(
            container.read(ledgerStartNotifierProvider),
            const LedgerStartState(),
          );
        }
      });

      test('들어오지 못했으면 묻지 않는다', () async {
        final push = FakePushRepository();

        await join(push, failure: JoinFailure.expired);

        expect(push.asks, 0);
      });
    });

    test('네트워크 오류처럼 예상하지 못한 실패는 스낵바로 알린다', () async {
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository()..failNextJoin = true,
      );
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);

      await container
          .read(ledgerStartNotifierProvider.notifier)
          .join('ABCDEFGH23');

      expect(
        container.read(ledgerStartNotifierProvider),
        const LedgerStartState(failure: LedgerStartFailure.join),
      );
    });

    test('코드를 고치면 이전 입력란 안내를 지운다', () async {
      final container = createContainer(auth: FakeAuthRepository(signedIn: me));
      await loadSignedInUser(container);
      recordStates(container, ledgerStartNotifierProvider);
      final notifier = container.read(ledgerStartNotifierProvider.notifier);

      await notifier.join('');
      expect(
        container.read(ledgerStartNotifierProvider).codeProblem,
        InviteCodeProblem.empty,
      );

      notifier.codeEdited();
      expect(container.read(ledgerStartNotifierProvider).codeProblem, isNull);
    });
  });
}
