import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/app_notification.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/notifications/notifications_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

AppNotification notice(String id, {String ledgerId = 'l1', int day = 1}) =>
    AppNotification(
      id: id,
      type: NotificationType.memberJoined,
      ledgerId: ledgerId,
      at: DateTime(2026, 10, day),
    );

void main() {
  /// 로그인하고 가계부를 받은 뒤 알림 화면을 연 것처럼 Notifier를 살려 둔다.
  Future<ProviderContainer> open({
    FakeAuthRepository? auth,
    FakeNotificationsRepository? notifications,
    FakePushRepository? push,
  }) async {
    final container = createContainer(
      auth: auth ?? FakeAuthRepository(signedIn: const AuthUser(uid: 'me')),
      ledgers: FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]),
      notifications: notifications,
      push: push,
    );
    await loadSignedInUser(container);
    container.listen(myLedgersProvider, (_, _) {});
    await container.read(myLedgersProvider.future);
    recordStates(container, notificationsNotifierProvider);
    await pumpEventQueue();
    return container;
  }

  NotificationsState stateOf(ProviderContainer container) =>
      container.read(notificationsNotifierProvider);

  NotificationsNotifier notifierOf(ProviderContainer container) =>
      container.read(notificationsNotifierProvider.notifier);

  group('목록', () {
    test('지금 가계부의 알림을 새것부터 받고, 새 알림이 오면 바로 더한다', () async {
      final notifications = FakeNotificationsRepository({
        'me': [notice('n1'), notice('n2', ledgerId: 'l2', day: 2)],
      });
      final container = await open(notifications: notifications);

      expect(stateOf(container).load, NotificationsLoad.ready);
      expect(stateOf(container).items.map((n) => n.id), ['n1']);

      notifications.put('me', [notice('n1'), notice('n3', day: 3)]);
      await pumpEventQueue();
      expect(stateOf(container).items.map((n) => n.id), ['n3', 'n1']);
    });

    test('처음 목록을 받지 못하면 실패로 그린다', () async {
      final container = await open(
        notifications: FakeNotificationsRepository()..failNextWatch = true,
      );

      expect(stateOf(container).load, NotificationsLoad.failed);
    });
  });

  group('이 기기의 알림', () {
    test('권한을 묻지 않고 상태를 읽어, 안 물었으면 켜기·거절했으면 설정 안내·허락했으면 없음이다', () async {
      for (final (answered, prompt) in [
        (null, PushPrompt.enable),
        (false, PushPrompt.openSettings),
        (true, PushPrompt.none),
      ]) {
        final push = FakePushRepository()..answered = answered;
        final container = await open(push: push);

        expect(stateOf(container).prompt, prompt);
        expect(push.asks, 0);
        // 이미 허락한 기기만 등록한다.
        expect(push.hasTokenDoc('me'), answered ?? false);
      }
    });

    test('상태를 읽지 못하면 아무것도 보이지 않는다', () async {
      final container = await open(
        push: FakePushRepository()..failNextPermission = true,
      );

      expect(stateOf(container).prompt, PushPrompt.none);
      expect(stateOf(container).failure, isNull);
    });

    test('켜면 권한을 묻고 등록한 뒤 단추를 없앤다', () async {
      final push = FakePushRepository();
      final container = await open(push: push);

      await notifierOf(container).enablePush();

      expect(push.tokensOf('me'), ['device-token-1']);
      expect(stateOf(container).prompt, PushPrompt.none);
      expect(stateOf(container).enabling, isFalse);
      expect(stateOf(container).failure, isNull);
    });

    test('허락하지 않으면 실패로 알리지 않고 휴대폰 설정 안내로 바꾼다', () async {
      final container = await open(push: FakePushRepository(grants: false));

      await notifierOf(container).enablePush();

      expect(stateOf(container).prompt, PushPrompt.openSettings);
      expect(stateOf(container).failure, isNull);
    });

    test('허락했는데 등록하지 못하면 알리고, 권한을 다시 읽어도 다시 시도를 남겨 다시 누를 수 있다', () async {
      final push = FakePushRepository()..online = false;
      final container = await open(push: push);
      final notifier = notifierOf(container);
      expect(stateOf(container).prompt, PushPrompt.enable);

      await notifier.enablePush();
      expect(stateOf(container).failure, NotificationsFailure.enablePush);
      expect(stateOf(container).prompt, PushPrompt.retryRegister);
      expect(stateOf(container).enabling, isFalse);

      notifier.failureShown();
      await notifier.refreshPermission();
      expect(stateOf(container).failure, isNull);
      expect(stateOf(container).prompt, PushPrompt.retryRegister);

      push.online = true;
      await notifier.enablePush();
      expect(push.tokensOf('me'), ['device-token-1']);
      expect(stateOf(container).prompt, PushPrompt.none);
    });

    test('기기가 토큰을 주지 않아도 등록하지 못한 것으로 알린다', () async {
      final container = await open(
        push: FakePushRepository(deviceGivesToken: false),
      );

      await notifierOf(container).enablePush();

      expect(stateOf(container).failure, NotificationsFailure.enablePush);
      expect(stateOf(container).prompt, PushPrompt.retryRegister);
    });

    test('권한을 묻다가 실패해 허락하지 않은 채면, 알리고 등록 실패가 아니라 알림 켜기를 남긴다', () async {
      final push = FakePushRepository()..failNextRequest = true;
      final container = await open(push: push);

      await notifierOf(container).enablePush();

      expect(stateOf(container).failure, NotificationsFailure.enablePush);
      expect(stateOf(container).prompt, PushPrompt.enable);
      expect(stateOf(container).enabling, isFalse);
      expect(push.registrations, 0);
    });

    test('권한을 묻다가 실패하고 허락했는지도 읽지 못하면, 알리고 알림 켜기를 남긴다', () async {
      final push = FakePushRepository();
      final container = await open(push: push);

      push
        ..failNextRequest = true
        ..failNextPermission = true;
      await notifierOf(container).enablePush();

      expect(stateOf(container).failure, NotificationsFailure.enablePush);
      expect(stateOf(container).prompt, PushPrompt.enable);
      expect(stateOf(container).enabling, isFalse);
    });

    test('등록에 실패하는 사이 휴대폰 설정에서 껐으면, 다시 시도가 아니라 설정 안내로 바꾼다', () async {
      final hold = Completer<void>();
      final push = FakePushRepository()..holdRegister = hold.future;
      final container = await open(push: push);

      final enabling = notifierOf(container).enablePush();
      await pumpEventQueue();
      push
        ..answered = false
        ..online = false;
      hold.complete();
      await enabling;

      expect(stateOf(container).prompt, PushPrompt.openSettings);
      expect(stateOf(container).enabling, isFalse);
      expect(stateOf(container).failure, isNull);
    });

    test('휴대폰 설정에서 켜고 돌아오면 안내를 없애고 이 기기를 등록한다', () async {
      final push = FakePushRepository()..answered = false;
      final container = await open(push: push);
      expect(stateOf(container).prompt, PushPrompt.openSettings);

      push.answered = true;
      await notifierOf(container).refreshPermission();

      expect(stateOf(container).prompt, PushPrompt.none);
      expect(push.tokensOf('me'), ['device-token-1']);
    });
  });

  group('이미 허락한 기기를 열 때 등록', () {
    test('묻지 않고 한 번 등록하고, 앱으로 돌아와도 되풀이하지 않는다', () async {
      final push = FakePushRepository()..answered = true;
      final container = await open(push: push);
      final notifier = notifierOf(container);

      expect(push.tokensOf('me'), ['device-token-1']);
      expect(stateOf(container).prompt, PushPrompt.none);

      await notifier.refreshPermission();
      await notifier.refreshPermission();
      expect((push.asks, push.registrations), (0, 1));
    });

    test('등록하지 못하면 알리지 않고 다시 시도를 보이고, 앱으로 돌아와도 되풀이하지 않는다', () async {
      for (final push in [
        FakePushRepository()..online = false,
        FakePushRepository(deviceGivesToken: false),
      ]) {
        push.answered = true;
        final container = await open(push: push);

        expect(stateOf(container).prompt, PushPrompt.retryRegister);
        expect(stateOf(container).enabling, isFalse);
        expect(stateOf(container).failure, isNull);

        await notifierOf(container).refreshPermission();
        expect(stateOf(container).prompt, PushPrompt.retryRegister);
        expect(push.registrations, 1);
      }
    });

    test('등록에 성공했으면 휴대폰 설정에서 껐다 켜고 돌아와도 다시 등록하지 않는다', () async {
      final push = FakePushRepository()..answered = true;
      final container = await open(push: push);
      final notifier = notifierOf(container);

      push.answered = false;
      await notifier.refreshPermission();
      expect(stateOf(container).prompt, PushPrompt.openSettings);

      push.answered = true;
      await notifier.refreshPermission();
      expect(stateOf(container).prompt, PushPrompt.none);
      expect(push.registrations, 1);
    });

    test('등록하는 중에 알림 켜기로 등록했으면, 늦게 온 실패가 단추를 되살리지 않는다', () async {
      final hold = Completer<void>();
      final push = FakePushRepository()
        ..answered = true
        ..holdRegister = hold.future;
      final container = await open(push: push);

      push.holdRegister = null;
      await notifierOf(container).enablePush();
      expect(stateOf(container).prompt, PushPrompt.none);

      push.online = false;
      hold.complete();
      await pumpEventQueue();
      expect(push.registrations, 2);
      expect(stateOf(container).prompt, PushPrompt.none);
      expect(stateOf(container).failure, isNull);
    });

    test('등록하는 중에 휴대폰 설정에서 껐으면, 늦게 온 결과가 설정 안내를 덮지 않는다', () async {
      final hold = Completer<void>();
      final push = FakePushRepository()
        ..answered = true
        ..holdRegister = hold.future;
      final container = await open(push: push);

      push.answered = false;
      await notifierOf(container).refreshPermission();
      expect(stateOf(container).prompt, PushPrompt.openSettings);

      hold.complete();
      await pumpEventQueue();
      expect(stateOf(container).prompt, PushPrompt.openSettings);
    });

    test('등록하는 중에 화면을 닫아도 늦게 온 실패로 오류가 나지 않는다', () async {
      final hold = Completer<void>();
      final push = FakePushRepository()
        ..answered = true
        ..holdRegister = hold.future;
      final container = await open(push: push);

      container.dispose();
      push.online = false;
      hold.complete();
      await pumpEventQueue();
      expect(push.registrations, 1);
    });

    // 조용한 등록과 '알림 켜기' 모두, 앞사람의 늦은 실패가 뒷사람의 화면에 남지 않는다.
    for (final (name, answered) in [('조용히', true), ('알림 켜기로', null)]) {
      test('$name 등록하는 중에 계정이 바뀌면, 앞사람의 늦은 실패가 새 상태를 덮지 않는다', () async {
        final hold = Completer<void>();
        final auth = FakeAuthRepository(signedIn: const AuthUser(uid: 'me'))
          ..signInAs = const AuthUser(uid: 'you');
        final push = FakePushRepository()
          ..answered = answered
          ..holdRegister = hold.future;
        final container = await open(auth: auth, push: push);
        if (answered == null) unawaited(notifierOf(container).enablePush());
        await pumpEventQueue();
        expect(push.registrations, 1);

        push.holdRegister = null;
        await auth.signInWithGoogle();
        await pumpEventQueue();
        expect(push.tokensOf('you'), ['device-token-1']);
        expect(stateOf(container).prompt, PushPrompt.none);
        expect(stateOf(container).enabling, isFalse);

        push.online = false;
        hold.complete();
        await pumpEventQueue();
        expect(stateOf(container).prompt, PushPrompt.none);
        expect(stateOf(container).failure, isNull);
      });
    }
  });
}
