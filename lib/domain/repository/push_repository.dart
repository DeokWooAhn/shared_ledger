/// 한 사람이 알림을 받을 수 있는 기기 수. 보안 규칙의 `users/{uid}` 토큰 목록 길이와 같다.
const pushTokensMax = 5;

/// 이 기기의 알림 권한.
enum PushPermission {
  /// 아직 묻지 않았다. 물으면 권한 창이 뜬다.
  notAsked,
  granted,

  /// 허락하지 않았거나 휴대폰 설정에서 껐다. 휴대폰 설정에서 켤 수 있다.
  denied,
}

/// 이 기기의 푸시 알림(2026-12-09).
///
/// 알림 권한을 묻고, 이 기기의 토큰을 내 토큰 목록(Firestore `users/{uid}`)에 넣고 뺀다.
/// 알림은 서버 함수(notifyMemberJoined, notifyMemberLeft)가 이 목록으로 보낸다. 앱은 받기만 한다.
abstract interface class PushRepository {
  /// 지금 알림 권한. 권한 창을 띄우지 않고 읽기만 한다.
  Future<PushPermission> permission();

  /// 알림 권한을 묻고 허락했으면 true를 돌려준다. 이미 답했으면 다시 묻지 않고 그 답을 돌려준다.
  Future<bool> requestPermission();

  /// 이 기기 토큰을 [uid]의 토큰 목록 맨 뒤에 넣고 true를 돌려준다. 이미 있으면 맨 뒤로 옮긴다.
  ///
  /// [pushTokensMax]개가 넘으면 오래된 것부터 버린다. 서버에서 읽어 합치는 트랜잭션이라 온라인에서만 된다.
  /// 기기가 토큰을 주지 않으면(iOS에서 APNs가 아직 준비되지 않은 경우 등) 아무것도 쓰지 않고 false를 돌려준다.
  Future<bool> registerDevice(String uid);

  /// 이 기기 토큰을 없애고, 없앴으면 true를 돌려준다. 로그아웃·탈퇴할 때 부른다.
  ///
  /// 다음에 이 기기로 로그인하는 사람에게 앞사람의 알림이 가지 않게 한다. 서버 목록에 남은 옛 토큰은
  /// 알림을 보낼 때 FCM이 거부하면 함수가 지운다. 연결이 없어 못 없앴으면 던지지 않고 false를 돌려준다.
  Future<bool> forgetDevice();

  /// [uid]의 토큰 목록을 지운다. 탈퇴할 때 계정을 지우기 전에 부른다. 목록이 없으면 아무것도 하지 않는다.
  ///
  /// 트랜잭션이라 온라인에서만 되고, 실패하면 그대로 던진다.
  Future<void> deleteTokens(String uid);
}
