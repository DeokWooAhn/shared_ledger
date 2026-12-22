import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/feedback/firestore_deletion_feedback_repository.dart';
import 'package:shared_ledger/domain/model/deletion_feedback.dart';

void main() {
  group('deletionFeedbackData', () {
    // 보안 규칙(deletionFeedback)의 hasOnly와 같아야 한다. 누가 남겼는지 알 수 있는 필드는 없다.
    test('기타가 아닌 사유는 reason·createdAt만 쓴다', () {
      final data = deletionFeedbackData(
        const DeletionFeedback(reason: DeletionReason.rarelyUsed),
      );

      expect(data.keys.toSet(), {'reason', 'createdAt'});
      expect(data['reason'], 'rarelyUsed');
      expect(data['createdAt'], FieldValue.serverTimestamp());
    });

    test('기타는 직접 적은 이유를 detail로 더 쓴다', () {
      final data = deletionFeedbackData(
        const DeletionFeedback(reason: DeletionReason.other, detail: '가상의 이유'),
      );

      expect(data.keys.toSet(), {'reason', 'detail', 'createdAt'});
      expect(data['reason'], 'other');
      expect(data['detail'], '가상의 이유');
      expect(data['createdAt'], FieldValue.serverTimestamp());
    });

    test('모든 사유를 enum 이름 그대로 쓴다', () {
      for (final reason in DeletionReason.values) {
        final detail = reason == DeletionReason.other ? '가상' : null;
        expect(
          deletionFeedbackData(
            DeletionFeedback(reason: reason, detail: detail),
          )['reason'],
          reason.name,
        );
      }
    });
  });
}
