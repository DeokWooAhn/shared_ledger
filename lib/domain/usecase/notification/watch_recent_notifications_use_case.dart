import '../../model/app_notification.dart';
import '../../repository/notifications_repository.dart';

/// [uid]가 받은 최근 알림 [notificationPageSize]건 가운데 [ledgerId] 가계부의 것만 새것부터 지켜본다.
///
/// 복합 색인을 만들지 않으려고 읽은 뒤에 거른다. 다른 가계부의 알림이 섞여 있으면 그만큼 적게 보인다.
class WatchRecentNotificationsUseCase {
  const WatchRecentNotificationsUseCase(this._notifications);

  final NotificationsRepository _notifications;

  Stream<List<AppNotification>> call({
    required String uid,
    required String ledgerId,
  }) => _notifications
      .watchRecent(uid)
      .map(
        (items) => List.unmodifiable([
          for (final item in items)
            if (item.ledgerId == ledgerId) item,
        ]),
      );
}
