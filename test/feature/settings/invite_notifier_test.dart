import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/settings/invite_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

void main() {
  test('처음에는 편집자로 초대하고, 고른 역할로 코드를 만든다', () async {
    final ledgers = FakeLedgerRepository();
    final container = createContainer(ledgers: ledgers);
    final states = recordStates(container, inviteNotifierProvider);
    final notifier = container.read(inviteNotifierProvider.notifier);
    expect(container.read(inviteNotifierProvider).role, MemberRole.editor);

    notifier.selectRole(MemberRole.viewer);
    await notifier.create(ledgerId: 'l1', createdBy: 'me');

    expect(ledgers.invites, [
      (ledgerId: 'l1', role: MemberRole.viewer, createdBy: 'me'),
    ]);
    expect(states.map((s) => s.pending), [false, true, false]);
    expect(container.read(inviteNotifierProvider).invite?.code, 'TESTCODE1A');
  });

  test('만들기에 실패하면 시트 안에 보여줄 실패를 켜고 역할은 그대로 둔다', () async {
    final container = createContainer(
      ledgers: FakeLedgerRepository()..failNextInvite = true,
    );
    recordStates(container, inviteNotifierProvider);
    final notifier = container.read(inviteNotifierProvider.notifier);

    notifier.selectRole(MemberRole.viewer);
    await notifier.create(ledgerId: 'l1', createdBy: 'me');

    expect(
      container.read(inviteNotifierProvider),
      const InviteState(role: MemberRole.viewer, failed: true),
    );
  });

  test('코드를 만든 뒤에는 역할을 바꾸거나 다시 만들지 않는다', () async {
    final ledgers = FakeLedgerRepository();
    final container = createContainer(ledgers: ledgers);
    recordStates(container, inviteNotifierProvider);
    final notifier = container.read(inviteNotifierProvider.notifier);

    await notifier.create(ledgerId: 'l1', createdBy: 'me');
    notifier.selectRole(MemberRole.viewer);
    await notifier.create(ledgerId: 'l1', createdBy: 'me');

    expect(ledgers.invites, hasLength(1));
    expect(container.read(inviteNotifierProvider).role, MemberRole.editor);
  });

  group('참여 알림', () {
    test('코드를 만들면 알림 권한을 묻고 이 기기를 내 토큰 목록에 넣는다', () async {
      final push = FakePushRepository();
      final container = createContainer(push: push);
      recordStates(container, inviteNotifierProvider);

      await container
          .read(inviteNotifierProvider.notifier)
          .create(ledgerId: 'l1', createdBy: 'me');

      expect(push.asks, 1);
      expect(push.tokensOf('me'), ['device-token-1']);
    });

    test('알림을 허락하지 않아도 코드는 그대로 보인다', () async {
      final push = FakePushRepository(grants: false);
      final container = createContainer(push: push);
      recordStates(container, inviteNotifierProvider);

      await container
          .read(inviteNotifierProvider.notifier)
          .create(ledgerId: 'l1', createdBy: 'me');

      expect(container.read(inviteNotifierProvider).invite?.code, 'TESTCODE1A');
      expect(push.hasTokenDoc('me'), isFalse);
    });

    test('알림 등록에 실패해도 코드는 그대로 보이고 실패로 알리지 않는다', () async {
      final push = FakePushRepository()..online = false;
      final container = createContainer(push: push);
      recordStates(container, inviteNotifierProvider);

      await container
          .read(inviteNotifierProvider.notifier)
          .create(ledgerId: 'l1', createdBy: 'me');

      final state = container.read(inviteNotifierProvider);
      expect((state.invite?.code, state.failed), ('TESTCODE1A', false));
    });

    test('코드를 만들지 못하면 알림 권한을 묻지 않는다', () async {
      final push = FakePushRepository();
      final container = createContainer(
        ledgers: FakeLedgerRepository()..failNextInvite = true,
        push: push,
      );
      recordStates(container, inviteNotifierProvider);

      await container
          .read(inviteNotifierProvider.notifier)
          .create(ledgerId: 'l1', createdBy: 'me');

      expect(push.asks, 0);
    });
  });
}
