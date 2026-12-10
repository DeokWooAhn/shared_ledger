import '../../repository/push_repository.dart';
import 'enable_join_notification_use_case.dart';

/// 푸시 알림 UseCase 묶음. 초대 시트가 읽는다. 로그아웃·탈퇴의 토큰 정리는 AuthUseCases가 맡는다.
class PushUseCases {
  PushUseCases(PushRepository push)
    : enableJoinNotification = EnableJoinNotificationUseCase(push);

  final EnableJoinNotificationUseCase enableJoinNotification;
}
