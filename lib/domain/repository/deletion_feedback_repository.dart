import '../model/deletion_feedback.dart';

/// 탈퇴 사유를 남기지 못했다(연결 문제, 서버 거부, 시간 초과).
class DeletionFeedbackWriteException implements Exception {
  const DeletionFeedbackWriteException();

  @override
  String toString() => 'DeletionFeedbackWriteException';
}

/// 회원 탈퇴 페이지에서 고른 탈퇴 사유를 모은다(2026-12-21).
abstract interface class DeletionFeedbackRepository {
  /// [feedback]을 익명으로 남긴다. 누가 남겼는지 알 수 없게 uid·이메일·이름을 넣지 않는다.
  ///
  /// 탈퇴하기 바로 전에 부른다(계정을 지우면 쓸 권한도 없어진다). 남기지 못하면 [DeletionFeedbackWriteException]을 던진다.
  Future<void> save(DeletionFeedback feedback);
}
