import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/widget/keep_all.dart';
import 'package:shared_ledger/domain/model/app_notification.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/notifications/notifications_screen.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const me = AuthUser(uid: 'me');
const mine = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  roles: {'partner-uid': MemberRole.editor},
);

const offMessage = '이 기기의 알림이 꺼져 있어요.\n켜 두면 새 소식을 바로 알려 드려요.';
const retryMessage = '알림을 받을 준비를 마치지 못했어요.\n연결을 확인하고 다시 시도해 주세요.';

/// 안내 카드의 단추 안에 있는 [label].
Finder enableButton(String label) => find.descendant(
  of: find.byKey(const Key('enable-push')),
  matching: find.text(label),
);

Finder inNotifications(Finder finder) =>
    find.descendant(of: find.byType(NotificationsScreen), matching: finder);

/// [id] 알림 줄 안의 [finder].
Finder inRow(String id, Finder finder) => find.descendant(
  of: find.byKey(ValueKey('notification-$id')),
  matching: finder,
);

/// 홈 머리말의 알림 단추로 알림 화면을 연다.
Future<void> openNotifications(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('home-notifications')));
  await settleRoute(tester);
}

Future<void> pumpNotifications(
  WidgetTester tester, {
  FakeNotificationsRepository? notifications,
  FakePushRepository? push,
  Size size = phoneSize,
}) async {
  await pumpApp(
    tester,
    auth: FakeAuthRepository(signedIn: me),
    ledgers: FakeLedgerRepository([mine]),
    notifications: notifications,
    push: push ?? (FakePushRepository()..answered = true),
    size: size,
  );
  await openNotifications(tester);
}

void main() {
  testWidgets('종류마다 문구·아이콘·시각을 날짜별로 묶어 새것부터 보인다', (tester) async {
    AppNotification notice(
      NotificationType type,
      DateTime at, {
      int count = 0,
      String ledgerId = 'l1',
      String? memberName = '바다',
    }) => AppNotification(
      id: '${type.name}-$ledgerId',
      type: type,
      ledgerId: ledgerId,
      at: at,
      memberName: memberName,
      count: count,
    );
    await pumpNotifications(
      tester,
      notifications: FakeNotificationsRepository({
        'me': [
          notice(NotificationType.memberJoined, DateTime(2026, 10, 12, 21, 30)),
          notice(NotificationType.memberLeft, DateTime(2026, 10, 13, 9)),
          notice(NotificationType.becameOwner, DateTime(2026, 10, 14, 9)),
          notice(
            NotificationType.plannedDue,
            DateTime(2026, 10, 14, 21),
            count: 3,
          ),
          notice(
            NotificationType.partnerEntries,
            DateTime(2026, 10, 15, 8, 5),
            count: 12,
          ),
          notice(
            NotificationType.memberLeft,
            DateTime(2026, 10, 15, 8),
            ledgerId: 'l2',
          ),
        ],
      }),
    );

    expect(inNotifications(find.text('알림')), findsOneWidget);
    expect(inNotifications(findSentence('90일이 지난 알림은 지워져요.')), findsOneWidget);
    for (final (id, message, time) in [
      ('partnerEntries-l1', '바다님이 내역 12건을 추가했어요.', '오전 8:05'),
      ('plannedDue-l1', '내일 나갈 고정 지출이 3건 있어요.', '오후 9:00'),
      ('becameOwner-l1', '바다님이 나가서 관리자가 됐어요.', '오전 9:00'),
      ('memberLeft-l1', '바다님이 가계부에서 나갔어요.', '오전 9:00'),
      ('memberJoined-l1', '바다님이 가계부에 들어왔어요.', '오후 9:30'),
    ]) {
      expect(inRow(id, findSentence(message)), findsOneWidget);
      expect(inRow(id, find.text(time)), findsOneWidget);
      expect(inRow(id, find.byType(Icon)), findsOneWidget);
    }
    // 다른 가계부의 알림은 섞지 않는다.
    expect(
      find.byKey(const ValueKey('notification-memberLeft-l2')),
      findsNothing,
    );
    final days = [
      '오늘',
      '어제',
      '10월 13일 (화)',
      '10월 12일 (월)',
    ].map((day) => tester.getTopLeft(inNotifications(find.text(day))).dy);
    expect(days, orderedEquals([...days]..sort()));
    // 허락한 기기에는 알림을 켜라는 안내가 없다.
    expect(find.byKey(const Key('push-prompt')), findsNothing);
  });

  testWidgets('탭 막대가 보이고, 뒤로 가면 홈으로 돌아와 구독을 끝낸다', (tester) async {
    final notifications = FakeNotificationsRepository();
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([mine]),
      notifications: notifications,
    );
    expect(notifications.watched, isEmpty);

    await openNotifications(tester);
    expect(find.byKey(HomeTab.home.key), findsOneWidget);
    expect(notifications.listening, 1);

    await tester.tap(find.byTooltip('홈으로 돌아가기'));
    await settleRoute(tester);
    expect(find.byType(NotificationsScreen), findsNothing);
    expect(find.byKey(const Key('home-notifications')), findsOneWidget);
    expect(notifications.listening, 0);
  });

  testWidgets('받은 알림이 없으면 안내한다', (tester) async {
    await pumpNotifications(tester);

    expect(
      inNotifications(findSentence('아직 받은 알림이 없어요.\n상대가 들어오거나 나가면 여기에 남아요.')),
      findsOneWidget,
    );
  });

  testWidgets('알림을 불러오지 못하면 다시 열어 달라고 한다', (tester) async {
    await pumpNotifications(
      tester,
      notifications: FakeNotificationsRepository()..failNextWatch = true,
    );

    expect(
      inNotifications(findSentence('알림을 불러오지 못했어요.\n잠시 후 다시 열어 주세요.')),
      findsOneWidget,
    );
  });

  testWidgets('아직 묻지 않은 기기는 알림 켜기를 누르면 권한을 묻고 등록한다', (tester) async {
    final push = FakePushRepository();
    await pumpNotifications(tester, push: push);
    expect(push.asks, 0);
    expect(findSentence(offMessage), findsOneWidget);
    expect(enableButton('알림 켜기'), findsOneWidget);

    await tester.tap(find.byKey(const Key('enable-push')));
    await settle(tester);

    expect(push.asks, 1);
    expect(push.tokensOf('me'), ['device-token-1']);
    expect(find.byKey(const Key('push-prompt')), findsNothing);
  });

  testWidgets('허락했는데 등록하지 못하면 알리고, 꺼져 있다는 말 대신 다시 시도하게 한다', (tester) async {
    final push = FakePushRepository()..online = false;
    await pumpNotifications(tester, push: push);

    await tester.tap(find.byKey(const Key('enable-push')));
    await settle(tester);
    expect(findSentence('알림을 켜지 못했어요.\n잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(findSentence(retryMessage), findsOneWidget);
    expect(findSentence(offMessage), findsNothing);
    expect(enableButton('다시 시도'), findsOneWidget);

    push.online = true;
    await tester.tap(find.byKey(const Key('enable-push')));
    await settle(tester);
    expect(push.tokensOf('me'), ['device-token-1']);
    expect(find.byKey(const Key('push-prompt')), findsNothing);
  });

  testWidgets('허락한 기기를 등록하지 못했으면 화면을 다시 열 때 조용히 다시 등록한다', (tester) async {
    final push = FakePushRepository()
      ..answered = true
      ..online = false;
    await pumpNotifications(tester, push: push);
    expect(findSentence(retryMessage), findsOneWidget);
    expect(findSentence(offMessage), findsNothing);
    expect(enableButton('다시 시도'), findsOneWidget);
    expect(find.byKey(const Key('notifications-failure')), findsNothing);

    // 다시 열어도 등록하지 못하면 단추가 그대로 보인다.
    await tester.tap(find.byTooltip('홈으로 돌아가기'));
    await settleRoute(tester);
    await openNotifications(tester);
    expect(find.byKey(const Key('enable-push')), findsOneWidget);
    expect(push.hasTokenDoc('me'), isFalse);

    await tester.tap(find.byTooltip('홈으로 돌아가기'));
    await settleRoute(tester);
    push.online = true;
    await openNotifications(tester);
    expect(push.tokensOf('me'), ['device-token-1']);
    expect(find.byKey(const Key('push-prompt')), findsNothing);
    expect(find.byKey(const Key('notifications-failure')), findsNothing);
    expect(push.asks, 0);
  });

  testWidgets('거절한 기기는 휴대폰 설정에서 켜라고 하고, 켜고 돌아오면 안내가 사라진다', (tester) async {
    final push = FakePushRepository()..answered = false;
    await pumpNotifications(tester, push: push);

    expect(
      findSentence('이 기기의 알림이 꺼져 있어요.\n휴대폰 설정에서 이 앱의 알림을 켜 주세요.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('enable-push')), findsNothing);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    push.answered = true;
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);

    expect(find.byKey(const Key('push-prompt')), findsNothing);
    expect(push.tokensOf('me'), ['device-token-1']);
  });

  testWidgets('화면 읽기 도구는 알림 한 줄을 문구와 시각으로 읽는다', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpNotifications(
      tester,
      notifications: FakeNotificationsRepository({
        'me': [
          AppNotification(
            id: 'n1',
            type: NotificationType.memberJoined,
            ledgerId: 'l1',
            at: DateTime(2026, 10, 15, 8, 40),
          ),
        ],
      }),
    );

    final label = tester
        .getSemantics(find.byKey(const ValueKey('notification-n1')))
        .label;
    expect(label.split('\n'), [keepAll('상대가 가계부에 들어왔어요.'), '오전 8:40']);
    semantics.dispose();
  });

  testWidgets('넓은 화면에서는 옆 탭 막대를 두고 목록을 가운데 640폭으로 둔다', (tester) async {
    await pumpNotifications(tester, size: tabletSize);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.getSize(inNotifications(find.byType(Card)).first).width, 640);
  });
}
