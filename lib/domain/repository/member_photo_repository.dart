import 'dart:typed_data';

import '../model/member.dart';

/// 프로필 사진을 올리거나 지우지 못한 이유.
enum MemberPhotoWriteFailure {
  /// 연결이 없거나 정한 시간 안에 서버가 답하지 않는다. 사진은 온라인에서만 바꾸고, 나중에 올리려고 쌓아 두지 않는다.
  offline,

  /// 그사이 가계부에서 나갔거나 역할·자리가 바뀌어 내 자리의 사진을 바꿀 수 없다(보안 규칙이 거부).
  notAllowed,

  /// 사진 파일은 올렸지만 이름표가 새 사진을 가리키게 됐는지 확인하지 못했다(경합·응답 유실·연결 끊김).
  /// 앞선 쓰기가 나중에 확정돼 잠시 뒤 이름표가 새 사진으로 바뀔 수 있으니 '못 바꿨다'고 단정하지 않는다.
  unconfirmed,
}

class MemberPhotoWriteException implements Exception {
  const MemberPhotoWriteException(this.reason);

  final MemberPhotoWriteFailure reason;

  @override
  String toString() => 'MemberPhotoWriteException($reason)';
}

/// 이름표의 프로필 사진을 올리고, 지우고, 받는다.
///
/// 사진(PNG)은 가계부 구성원만 읽을 수 있는 저장소에 두고, 이름표의 포인터([MemberPhoto])가 지금 사진을 가리킨다.
/// 쓰기는 온라인에서만 되고, 이름표를 바꿀 때 변경 기록을 같은 트랜잭션으로 남긴다.
abstract interface class MemberPhotoRepository {
  /// [slot] 자리 이름표가 가리키는 [photo]의 PNG를 받는다(최대 [memberPhotoMaxBytes]).
  ///
  /// 파일이 없거나 읽을 권한이 없으면(지웠거나 바꾼 사진, 나간 사람의 사진) null이다. 연결 문제 같은 다른 실패는 그대로 던진다.
  Future<Uint8List?> download({
    required MemberSlot slot,
    required MemberPhoto photo,
  });

  /// [uid]가 앉은 [slot] 자리의 사진을 [png]로 바꾼다. 새 파일을 올린 뒤 이름표가 가리키게 하고, 바꾸기 전 파일은 지운다.
  ///
  /// 이름표가 생기기 전에 만든 가계부면 이름표를 만든다. 실패하면 [MemberPhotoWriteException]을 던진다.
  ///
  /// **실패해도 이름표가 바꾸기 전 사진을 가리킨다고 단정할 수 없다.** 트랜잭션은 다시 실행되므로,
  /// 마지막 시도의 오류([MemberPhotoWriteFailure.notAllowed]도 마찬가지다)로 앞선 시도가 확정되지 않았다고 볼 수 없다.
  /// [MemberPhotoWriteFailure.unconfirmed]는 그것을 드러내 놓고 알리는 값일 뿐, 다른 실패가 확정 실패라는 뜻은 아니다.
  /// 그래서 실패하면 올린 새 파일을 종류에 관계없이 지우지 않는다.
  Future<void> save({
    required String ledgerId,
    required MemberSlot slot,
    required Uint8List png,
    required String uid,
  });

  /// [slot] 자리 이름표의 사진을 지운다. 이름표에서 먼저 지우고 파일은 그 뒤에 지운다(파일을 못 지워도 사진은 지워진 것이다).
  ///
  /// 이미 사진이 없으면 아무것도 쓰지 않는다(변경 기록도 남기지 않는다). 실패하면 [MemberPhotoWriteException]을 던진다.
  Future<void> remove({
    required String ledgerId,
    required MemberSlot slot,
    required String uid,
  });
}
