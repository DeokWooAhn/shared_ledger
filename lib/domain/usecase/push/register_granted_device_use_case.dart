import '../../repository/push_repository.dart';

/// 이미 알림을 허락한 기기를 조용히 등록하고, 등록했으면 true를 돌려준다. 권한 창을 띄우지 않는다.
///
/// 로그아웃하면 이 기기 토큰을 없애므로, 다시 로그인했을 때 권한을 묻지 않고도 알림이 이어지게 한다.
/// 허락하지 않았으면 아무것도 쓰지 않고 false다. 저장소의 실패는 그대로 던진다.
class RegisterGrantedDeviceUseCase {
  const RegisterGrantedDeviceUseCase(this._push);

  final PushRepository _push;

  Future<bool> call({required String uid}) async {
    if (await _push.permission() != PushPermission.granted) return false;
    return _push.registerDevice(uid);
  }
}
