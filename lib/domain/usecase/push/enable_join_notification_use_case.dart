import '../../repository/push_repository.dart';

/// 상대가 들어오면 알림을 받도록 이 기기를 등록한다. 관리자가 초대 코드를 만들 때 부른다.
///
/// 알림 권한을 묻고, 허락하면 이 기기 토큰을 [uid]의 목록에 넣는다. 등록했으면 true,
/// 허락하지 않았거나 기기가 토큰을 주지 않으면 false다. 저장소의 실패는 그대로 던진다.
class EnableJoinNotificationUseCase {
  const EnableJoinNotificationUseCase(this._push);

  final PushRepository _push;

  Future<bool> call({required String uid}) async {
    if (!await _push.requestPermission()) return false;
    return _push.registerDevice(uid);
  }
}
