import '../../repository/notifications_repository.dart';
import 'watch_recent_notifications_use_case.dart';

/// 알림 내역 UseCase 묶음. 알림 내역 공급자가 읽는다.
///
/// 내역을 남기는 것은 서버 함수이고, 탈퇴하거나 회원가입을 취소할 때 지우는 것은 AuthUseCases가 맡는다.
class NotificationUseCases {
  NotificationUseCases(NotificationsRepository notifications)
    : watchRecentNotifications = WatchRecentNotificationsUseCase(notifications);

  final WatchRecentNotificationsUseCase watchRecentNotifications;
}
