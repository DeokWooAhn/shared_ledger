import '../../repository/auth_repository.dart';
import '../../repository/push_repository.dart';

/// 로그아웃한다. 성공하면 화면 이동 규칙(router.dart)이 로그인 화면으로 옮긴다.
///
/// 로그아웃한 다음 이 기기의 알림 토큰을 없앤다. 같은 기기로 다른 사람이 로그인하면 앞사람의 알림이 가지 않게 하려는 것이다.
/// 토큰을 먼저 없애면, 진행 중이던 기기 등록이 로그아웃이 끝나기 전에 새 토큰을 앞사람 목록에 넣을 수 있다.
/// 이 순서면 그 전에 넣은 토큰은 없어지고, 로그아웃한 뒤의 등록은 보안 규칙이 막는다(본인만 쓴다).
/// 연결이 없어 토큰을 못 없애도(false) 로그아웃은 된 것이다.
class SignOutUseCase {
  const SignOutUseCase(this._auth, this._push);

  final AuthRepository _auth;
  final PushRepository _push;

  Future<void> call() async {
    await _auth.signOut();
    await _push.forgetDevice();
  }
}
