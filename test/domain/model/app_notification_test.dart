import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/app_notification.dart';

void main() {
  test('건수가 필요한 종류는 고정 지출 예정과 상대의 내역 추가다', () {
    expect(NotificationType.values.where((type) => type.needsCount), [
      NotificationType.plannedDue,
      NotificationType.partnerEntries,
    ]);
  });

  test('값이 같으면 같은 알림이다', () {
    AppNotification notice({int count = 2, String? memberName}) =>
        AppNotification(
          id: 'n1',
          type: NotificationType.plannedDue,
          ledgerId: 'l1',
          at: DateTime(2026, 10, 15),
          memberName: memberName,
          count: count,
        );

    expect(notice(), notice());
    expect(notice().hashCode, notice().hashCode);
    expect(notice(), isNot(notice(count: 3)));
    expect(notice(memberName: '하늘'), isNot(notice()));
  });
}
