import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/model/deletion_feedback.dart';
import '../../domain/repository/deletion_feedback_repository.dart';

/// 탈퇴 사유를 남길 때 서버의 답을 기다리는 시간. 탈퇴를 오래 붙잡지 않는다.
const deletionFeedbackTimeout = Duration(seconds: 10);

/// [DeletionFeedbackRepository]의 Firestore 구현. `deletionFeedback` 컬렉션에 자동 id로 문서 하나를 만든다.
class FirestoreDeletionFeedbackRepository
    implements DeletionFeedbackRepository {
  FirestoreDeletionFeedbackRepository(
    this._firestore, {
    this.timeout = deletionFeedbackTimeout,
  });

  final FirebaseFirestore _firestore;

  /// 서버의 답을 기다리는 시간. 넘으면 [DeletionFeedbackWriteException]이다.
  final Duration timeout;

  @override
  Future<void> save(DeletionFeedback feedback) async {
    try {
      await _firestore
          .collection('deletionFeedback')
          .add(deletionFeedbackData(feedback))
          .timeout(timeout);
    } on FirebaseException {
      throw const DeletionFeedbackWriteException();
    } on TimeoutException {
      throw const DeletionFeedbackWriteException();
    }
  }
}

/// 새 탈퇴 사유 문서의 필드. 보안 규칙(`deletionFeedback`)이 받는 필드와 같다.
///
/// `detail`은 기타일 때만 넣는다. 누가 남겼는지 알 수 있는 값(uid·이메일·이름)은 넣지 않는다.
Map<String, Object> deletionFeedbackData(DeletionFeedback feedback) => {
  'reason': feedback.reason.name,
  if (feedback.detail case final detail?) 'detail': detail,
  'createdAt': FieldValue.serverTimestamp(),
};
