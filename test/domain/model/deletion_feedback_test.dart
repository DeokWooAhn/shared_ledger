import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/deletion_feedback.dart';

void main() {
  group('탈퇴 사유 검사', () {
    test('사유를 고르지 않으면 문제다', () {
      expect(
        deletionFeedbackProblemOf(null, ''),
        DeletionFeedbackProblem.missingReason,
      );
      expect(
        deletionFeedbackProblemOf(null, '가상의 이유'),
        DeletionFeedbackProblem.missingReason,
      );
    });

    test('기타가 아닌 사유는 글이 없어도 된다', () {
      for (final reason in DeletionReason.values) {
        if (reason == DeletionReason.other) continue;
        expect(
          deletionFeedbackProblemOf(reason, ''),
          isNull,
          reason: '$reason',
        );
      }
    });

    test('기타는 앞뒤 공백을 뺀 글이 있어야 한다', () {
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, ''),
        DeletionFeedbackProblem.missingDetail,
      );
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, '  \n '),
        DeletionFeedbackProblem.missingDetail,
      );
      expect(deletionFeedbackProblemOf(DeletionReason.other, ' 가상 '), isNull);
    });

    test('기타 글은 앞뒤 공백을 빼고 500자까지다', () {
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, '가' * 500),
        isNull,
      );
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, ' ${'가' * 500} '),
        isNull,
      );
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, '가' * 501),
        DeletionFeedbackProblem.detailTooLong,
      );
    });

    test('길이는 보안 규칙처럼 UTF-16 단위로 세서 이모지는 한 개가 두 자다', () {
      // 규칙 테스트에서 '😀' 250개는 받고 251개는 거부하는 것을 확인했다(firestore-tests/rules.test.js).
      expect(deletionDetailLengthOf('😀'), 2);
      expect(deletionDetailLengthOf(' ${'😀' * 3} '), 6);
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, '😀' * 250),
        isNull,
      );
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, '😀' * 251),
        DeletionFeedbackProblem.detailTooLong,
      );
      expect(
        deletionFeedbackProblemOf(DeletionReason.other, '😀' * 500),
        DeletionFeedbackProblem.detailTooLong,
      );
    });

    test('기타가 아니면 글 길이를 보지 않는다(남기지 않는다)', () {
      expect(
        deletionFeedbackProblemOf(DeletionReason.hardToUse, '가' * 501),
        isNull,
      );
    });
  });

  group('남길 값', () {
    test('기타면 앞뒤 공백을 뺀 글을 넣는다', () {
      expect(
        deletionFeedbackOf(DeletionReason.other, '  가상의 이유 \n'),
        const DeletionFeedback(reason: DeletionReason.other, detail: '가상의 이유'),
      );
    });

    test('기타가 아니면 글이 있어도 넣지 않는다', () {
      expect(
        deletionFeedbackOf(DeletionReason.switchedApp, '가상의 이유'),
        const DeletionFeedback(reason: DeletionReason.switchedApp),
      );
    });
  });

  test('보안 규칙이 받는 사유 이름은 일곱 가지다', () {
    // 이름이 그대로 Firestore 값이다. 바꾸면 firestore.rules의 목록도 같이 고친다.
    expect(DeletionReason.values.map((r) => r.name), [
      'rarelyUsed',
      'partnerStopped',
      'hardToUse',
      'missingFeature',
      'switchedApp',
      'tooManyErrors',
      'other',
    ]);
  });
}
