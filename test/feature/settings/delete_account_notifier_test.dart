import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/deletion_feedback.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/settings/delete_account_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');
const solo = Ledger(id: 'solo', name: '혼자 가계부', ownerUid: 'me');
const invited = Ledger(
  id: 'invited',
  name: '들어간 가계부',
  ownerUid: 'partner',
  roles: {'me': MemberRole.editor},
);

/// 사유(자주 쓰지 않아요)를 고르고 동의한 상태.
const ready = DeleteAccountState(
  reason: DeletionReason.rarelyUsed,
  agreed: true,
);

/// 로그인하고 가계부 목록까지 받은 컨테이너.
Future<ProviderContainer> signedIn(
  FakeAuthRepository auth,
  FakeLedgerRepository ledgers, {
  FakeDeletionFeedbackRepository? deletionFeedback,
}) async {
  final container = createContainer(
    auth: auth,
    ledgers: ledgers,
    deletionFeedback: deletionFeedback,
  );
  await loadSignedInUser(container);
  container
    ..listen(myLedgersProvider, (_, _) {})
    ..listen(deletingAccountProvider, (_, _) {});
  await container.read(myLedgersProvider.future);
  return container;
}

/// 사유(자주 쓰지 않아요)를 고르고 동의한다.
void chooseAndAgree(ProviderContainer container) {
  container.read(deleteAccountNotifierProvider.notifier)
    ..selectReason(DeletionReason.rarelyUsed)
    ..setAgreed(true);
}

void main() {
  test('다시 로그인한 뒤 고른 사유를 남기고 내 가계부에서 모두 나가 계정을 지운다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final ledgers = FakeLedgerRepository([solo, invited]);
    final feedback = FakeDeletionFeedbackRepository();
    final container = await signedIn(auth, ledgers, deletionFeedback: feedback);
    final states = recordStates(container, deleteAccountNotifierProvider);
    chooseAndAgree(container);

    final deleted = await container
        .read(deleteAccountNotifierProvider.notifier)
        .deleteAccount();

    expect(deleted, isTrue);
    expect(ledgers.leaves.map((l) => l.ledgerId), ['solo', 'invited']);
    expect(auth.deleteCalls, 1);
    expect(feedback.saved, [
      const DeletionFeedback(reason: DeletionReason.rarelyUsed),
    ]);
    expect(states, contains(ready));
    expect(
      states[states.indexOf(ready) + 1],
      const DeleteAccountState(
        reason: DeletionReason.rarelyUsed,
        agreed: true,
        deleting: true,
      ),
    );
    await pumpEventQueue();
    expect(container.read(authUserProvider).value, isNull);
    expect(container.read(deletingAccountProvider), isFalse);
  });

  test('기타를 고르면 적은 글(앞뒤 공백을 뺀 것)이 UseCase로 간다', () async {
    final feedback = FakeDeletionFeedbackRepository();
    final container = await signedIn(
      FakeAuthRepository(signedIn: me),
      FakeLedgerRepository([solo]),
      deletionFeedback: feedback,
    );
    recordStates(container, deleteAccountNotifierProvider);
    final notifier = container.read(deleteAccountNotifierProvider.notifier)
      ..selectReason(DeletionReason.other)
      ..setAgreed(true);

    // 기타는 글을 적어야 누를 수 있다.
    expect(container.read(deleteAccountNotifierProvider).canSubmit, isFalse);
    notifier.setDetail('  가상의 이유 ');
    expect(container.read(deleteAccountNotifierProvider).canSubmit, isTrue);

    expect(await notifier.deleteAccount(), isTrue);
    expect(feedback.saved, [
      const DeletionFeedback(reason: DeletionReason.other, detail: '가상의 이유'),
    ]);
  });

  test('사유를 고르지 않았거나 동의하지 않았으면 아무것도 하지 않는다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final ledgers = FakeLedgerRepository([solo]);
    final feedback = FakeDeletionFeedbackRepository();
    final container = await signedIn(auth, ledgers, deletionFeedback: feedback);
    recordStates(container, deleteAccountNotifierProvider);
    final notifier = container.read(deleteAccountNotifierProvider.notifier);

    // 동의만 했다.
    notifier.setAgreed(true);
    expect(await notifier.deleteAccount(), isFalse);
    // 사유만 골랐다.
    notifier
      ..setAgreed(false)
      ..selectReason(DeletionReason.hardToUse);
    expect(await notifier.deleteAccount(), isFalse);
    // 기타인데 공백만 적었다.
    notifier
      ..setAgreed(true)
      ..selectReason(DeletionReason.other)
      ..setDetail('   ');
    expect(await notifier.deleteAccount(), isFalse);

    expect(auth.reauthCalls, 0);
    expect(ledgers.leaves, isEmpty);
    expect(feedback.saved, isEmpty);
    expect(container.read(deletingAccountProvider), isFalse);
  });

  test('탈퇴하는 동안 탈퇴 중 표시를 켜 두고 고른 것을 바꾸지 않으며, 끝나면 끈다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final hold = Completer<void>();
    auth
      ..holdDelete = hold.future
      ..failNextDelete = true;
    final container = await signedIn(auth, FakeLedgerRepository([solo]));
    recordStates(container, deleteAccountNotifierProvider);
    chooseAndAgree(container);
    final notifier = container.read(deleteAccountNotifierProvider.notifier);

    final deleting = notifier.deleteAccount();
    await pumpEventQueue();
    // 가계부에서는 나갔지만 계정을 지우기 전이다.
    expect(container.read(myLedgersProvider).value, isEmpty);
    expect(container.read(deletingAccountProvider), isTrue);
    notifier
      ..selectReason(DeletionReason.other)
      ..setAgreed(false);
    expect(
      container.read(deleteAccountNotifierProvider),
      const DeleteAccountState(
        reason: DeletionReason.rarelyUsed,
        agreed: true,
        deleting: true,
      ),
    );

    hold.complete();
    expect(await deleting, isFalse);
    expect(
      container.read(deleteAccountNotifierProvider).failure,
      DeleteAccountFailure.failed,
    );
    expect(container.read(deletingAccountProvider), isFalse);
  });

  test('다시 로그인을 취소하면 아무것도 바꾸지 않고, 고른 것은 그대로 둔다', () async {
    final auth = FakeAuthRepository(signedIn: me)..cancelNextReauth = true;
    final ledgers = FakeLedgerRepository([solo]);
    final feedback = FakeDeletionFeedbackRepository();
    final container = await signedIn(auth, ledgers, deletionFeedback: feedback);
    recordStates(container, deleteAccountNotifierProvider);
    chooseAndAgree(container);

    expect(
      await container
          .read(deleteAccountNotifierProvider.notifier)
          .deleteAccount(),
      isFalse,
    );

    expect(ledgers.leaves, isEmpty);
    expect(auth.deleteCalls, 0);
    expect(feedback.saved, isEmpty);
    expect(container.read(deleteAccountNotifierProvider), ready);
    expect(container.read(deletingAccountProvider), isFalse);
  });

  test('다른 계정으로 다시 로그인하면 그렇게 알리고, 알린 뒤 끈다', () async {
    final auth = FakeAuthRepository(signedIn: me)..wrongAccountOnReauth = true;
    final container = await signedIn(auth, FakeLedgerRepository([solo]));
    final notifier = container.read(deleteAccountNotifierProvider.notifier);
    recordStates(container, deleteAccountNotifierProvider);
    chooseAndAgree(container);

    expect(await notifier.deleteAccount(), isFalse);

    expect(
      container.read(deleteAccountNotifierProvider).failure,
      DeleteAccountFailure.wrongAccount,
    );
    notifier.failureShown();
    expect(container.read(deleteAccountNotifierProvider), ready);
  });

  test('연결이 없어 가계부에서 나가지 못하면 계정을 지우지 않고 알린다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final container = await signedIn(
      auth,
      FakeLedgerRepository([invited])..offline = true,
    );
    recordStates(container, deleteAccountNotifierProvider);
    chooseAndAgree(container);

    expect(
      await container
          .read(deleteAccountNotifierProvider.notifier)
          .deleteAccount(),
      isFalse,
    );

    expect(
      container.read(deleteAccountNotifierProvider).failure,
      DeleteAccountFailure.offline,
    );
    expect(auth.deleteCalls, 0);
  });

  test('가계부에서 나간 뒤 서버에서 목록을 확인하지 못하면 계정을 지우지 않고 연결 문제로 알린다', () async {
    final auth = FakeAuthRepository(signedIn: me);
    final ledgers = FakeLedgerRepository([solo])..failNextFetch = true;
    final feedback = FakeDeletionFeedbackRepository();
    final container = await signedIn(auth, ledgers, deletionFeedback: feedback);
    recordStates(container, deleteAccountNotifierProvider);
    chooseAndAgree(container);

    expect(
      await container
          .read(deleteAccountNotifierProvider.notifier)
          .deleteAccount(),
      isFalse,
    );

    expect(ledgers.leaves.map((l) => l.ledgerId), ['solo']);
    expect(
      container.read(deleteAccountNotifierProvider).failure,
      DeleteAccountFailure.offline,
    );
    expect(feedback.saved, isEmpty);
    expect(auth.deleteCalls, 0);
    expect(container.read(deletingAccountProvider), isFalse);
  });
}
