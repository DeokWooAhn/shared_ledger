import '../../repository/auth_repository.dart';
import '../../repository/push_repository.dart';

/// 로그아웃한다. 성공하면 화면 이동 규칙(router.dart)이 로그인 화면으로 옮긴다.
///
/// 먼저 이 기기의 알림 토큰을 없앤다. 같은 기기로 다른 사람이 로그인하면 앞사람의 알림이 가지 않게 하려는 것이다.
/// 연결이 없어 토큰을 못 없애도(false) 로그아웃은 한다.
class SignOutUseCase {
  const SignOutUseCase(this._auth, this._push);

  final AuthRepository _auth;
  final PushRepository _push;

  Future<void> call() async {
    await _push.forgetDevice();
    await _auth.signOut();
  }
}
