import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/activity.dart';

void main() {
  test('이름표·프로필 사진·가계부 이름을 바꾼 기록만 숨긴다', () {
    expect(ActivityAction.values.where((action) => action.isHidden), [
      ActivityAction.ledgerRename,
      ActivityAction.memberRename,
      ActivityAction.memberPhotoSet,
      ActivityAction.memberPhotoRemove,
    ]);
  });

  test('숨길 동작도 예전 기록을 읽을 수 있게 Firestore 값은 남긴다', () {
    expect(
      [
        'ledger.rename',
        'member.rename',
        'member.photoSet',
        'member.photoRemove',
      ].map(ActivityAction.fromCode),
      everyElement(isNotNull),
    );
  });

  test('모르는 동작의 기록은 숨기지 않는다', () {
    const unknown = Activity(id: 'a1', actorUid: 'me', summary: '새 동작');
    const renamed = Activity(
      id: 'a2',
      actorUid: 'me',
      action: ActivityAction.memberRename,
      summary: "이름표 '바다'",
    );

    expect(unknown.isHidden, isFalse);
    expect(renamed.isHidden, isTrue);
  });
}
