import '../model/app_notification.dart';

/// 내가 받은 알림의 내역(2026-12-24).
///
/// 서버 함수가 알림을 보낼 때 받는 사람의 내역에 남긴다. 앱은 읽고 지우기만 하고, 90일이 지난 것은 서버가 지운다.
abstract interface class NotificationsRepository {
  /// [uid]가 받은 최근 알림 [limit]건, 새것부터. 새 알림이 오면 다시 알린다.
  ///
  /// 여러 가계부의 알림이 섞여 있을 수 있다. 앱이 모르는 종류와 건수가 필요한데 없는 알림은 빠진다.
  Stream<List<AppNotification>> watchRecent(
    String uid, {
    int limit = notificationPageSize,
  });

  /// [uid]의 알림 내역을 모두 지운다. 탈퇴하거나 회원가입을 취소할 때 계정을 지우기 전에 부른다. 내역이 없으면 아무것도 하지 않는다.
  ///
  /// 온라인에서만 되고, 연결이 없으면 기다리지 않고 실패를 그대로 던진다. 도중에 실패하면 앞에서 지운 것은 지워진 채다.
  Future<void> deleteAll(String uid);
}
