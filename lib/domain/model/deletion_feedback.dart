// 회원 탈퇴 페이지에서 고르는 탈퇴 사유(2026-12-21). 누가 남겼는지 알 수 없게 익명으로 모은다.

/// 탈퇴하는 이유. 이름이 그대로 Firestore 값(`deletionFeedback`의 `reason`)이 된다.
/// 값을 더하거나 바꾸면 보안 규칙(`firestore.rules`)의 목록도 같이 고친다.
enum DeletionReason {
  /// 자주 쓰지 않는다.
  rarelyUsed,

  /// 함께 쓰던 사람이 쓰지 않는다.
  partnerStopped,

  /// 쓰기 불편하다.
  hardToUse,

  /// 필요한 기능이 없다.
  missingFeature,

  /// 다른 가계부로 옮긴다.
  switchedApp,

  /// 오류가 잦다.
  tooManyErrors,

  /// 기타. 이유를 직접 적는다([DeletionFeedback.detail]).
  other,
}

/// 기타 이유로 직접 적을 수 있는 글자 수. 보안 규칙의 `detail` 길이(500)와 같고, 같은 단위로 센다([deletionDetailLengthOf]).
const deletionDetailMaxLength = 500;

/// 기타 칸의 글 [detail]을 [deletionDetailMaxLength]와 견줄 길이. 앞뒤 공백을 뺀 글을 UTF-16 단위로 센다.
///
/// 보안 규칙의 `size()`가 UTF-16 단위로 센다. 규칙 테스트(`firestore-tests/rules.test.js`의 탈퇴 사유)에서
/// '😀'(코드 포인트 하나, UTF-16 두 칸) 250개는 받고 251개는 거부하는 것을 확인했다(2026-12-21, 에뮬레이터).
/// 그래서 이모지는 한 개가 두 자로 세어진다. 입력란의 글자 수 표시도 이 값을 쓴다.
int deletionDetailLengthOf(String detail) => detail.trim().length;

/// 남길 탈퇴 사유. [detail]은 [DeletionReason.other]일 때만 있다(앞뒤 공백을 뺀 글).
class DeletionFeedback {
  const DeletionFeedback({required this.reason, this.detail});

  final DeletionReason reason;
  final String? detail;

  @override
  bool operator ==(Object other) =>
      other is DeletionFeedback &&
      other.reason == reason &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(reason, detail);
}

/// 탈퇴 사유를 남기기 전에 하는 검사의 문제.
enum DeletionFeedbackProblem {
  /// 사유를 고르지 않았다.
  missingReason,

  /// 기타를 골랐는데 이유를 적지 않았다.
  missingDetail,

  /// 기타 이유가 [deletionDetailMaxLength]자를 넘는다.
  detailTooLong,
}

/// 고른 사유 [reason]과 기타 칸의 글 [detail]을 검사한다. 문제가 없으면 null.
///
/// [detail]은 기타일 때만 보고, 앞뒤 공백을 뺀 글로 센다. 길이는 보안 규칙과 같은 UTF-16 단위다([deletionDetailLengthOf]).
DeletionFeedbackProblem? deletionFeedbackProblemOf(
  DeletionReason? reason,
  String detail,
) {
  if (reason == null) return DeletionFeedbackProblem.missingReason;
  if (reason != DeletionReason.other) return null;
  final length = deletionDetailLengthOf(detail);
  if (length == 0) return DeletionFeedbackProblem.missingDetail;
  if (length > deletionDetailMaxLength) {
    return DeletionFeedbackProblem.detailTooLong;
  }
  return null;
}

/// 검사를 마친 [reason]과 [detail]로 남길 값을 만든다. 기타면 앞뒤 공백을 뺀 글을 넣고, 아니면 글을 버린다.
DeletionFeedback deletionFeedbackOf(DeletionReason reason, String detail) =>
    DeletionFeedback(
      reason: reason,
      detail: reason == DeletionReason.other ? detail.trim() : null,
    );
