import '../../repository/auth_repository.dart';
import '../../repository/notifications_repository.dart';
import '../../repository/push_repository.dart';

/// 회원가입을 취소한다. 닉네임 화면에서 뒤로 가 확인하면 방금 만든 계정을 지운다.
///
/// **가계부가 없는 사람만 쓴다.** 가계부에서 나가지 않고 계정만 지우므로, 가계부가 있으면 탈퇴(`DeleteAccountUseCase`)를 쓴다.
///
/// 1. 내 알림 토큰 목록과 알림 내역을 지우고 이 기기 토큰을 없앤다(`DeleteAccountUseCase`와 같다). 계정을 지우면 내 문서를 지울 권한도 없어진다.
/// 2. 이번 앱 실행에서 한 로그인으로 다시 로그인 없이 지운다. 지웠으면 true.
/// 3. 그 로그인이 없거나 오래됐으면 한 번 더 로그인한 뒤 지운다. 다시 로그인을 취소하면 계정은 남고 false다.
///
/// 지우면 로그아웃 상태가 되어 화면 이동 규칙(router.dart)이 로그인 화면으로 옮긴다.
/// 다른 계정으로 다시 로그인하면 `AccountDeletionException`을 던진다.
/// 토큰 목록이나 알림 내역을 지우지 못하면 저장소의 실패를 그대로 던지고 계정은 지우지 않는다.
class CancelSignUpUseCase {
  const CancelSignUpUseCase(this._auth, this._push, this._notifications);

  final AuthRepository _auth;
  final PushRepository _push;
  final NotificationsRepository _notifications;

  Future<bool> call({required String uid}) async {
    await _push.deleteTokens(uid);
    await _notifications.deleteAll(uid);
    await _push.forgetDevice();
    if (await _auth.deleteRecentlySignedInAccount()) return true;
    if (!await _auth.reauthenticate()) return false;
    await _auth.deleteAccount();
    return true;
  }
}
