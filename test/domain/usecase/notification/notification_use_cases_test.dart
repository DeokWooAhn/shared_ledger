import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/app_notification.dart';
import 'package:shared_ledger/domain/usecase/notification/notification_use_cases.dart';

import '../../../../testing/fakes.dart';

AppNotification notice(String id, {String ledgerId = 'l1', int day = 1}) =>
    AppNotification(
      id: id,
      type: NotificationType.memberJoined,
      ledgerId: ledgerId,
      at: DateTime(2026, 10, day),
    );

void main() {
  test('내 최근 알림 50건 가운데 지금 가계부의 것만 새것부터 지켜본다', () async {
    final notifications = FakeNotificationsRepository({
      'me': [
        notice('old', day: 1),
        notice('other-ledger', ledgerId: 'l2', day: 2),
        notice('new', day: 3),
      ],
      'partner': [notice('partner', day: 4)],
    });

    final items = await NotificationUseCases(
      notifications,
    ).watchRecentNotifications(uid: 'me', ledgerId: 'l1').first;

    expect(items.map((item) => item.id), ['new', 'old']);
    expect(notifications.watched, [(uid: 'me', limit: 50)]);
  });
}
