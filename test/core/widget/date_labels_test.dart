import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/widget/date_labels.dart';

import '../../../testing/provider_container.dart' show testNow;

void main() {
  test('날짜는 오늘·어제, 그 밖에는 월·일·요일, 해가 다르면 연도까지 적는다', () {
    expect(activityDayLabel(DateTime(2026, 10, 15, 23), today: testNow), '오늘');
    expect(activityDayLabel(DateTime(2026, 10, 14), today: testNow), '어제');
    expect(
      activityDayLabel(DateTime(2026, 10, 12), today: testNow),
      '10월 12일 (월)',
    );
    expect(
      activityDayLabel(DateTime(2025, 12, 31), today: testNow),
      '2025년 12월 31일 (수)',
    );
    // 달이 바뀌는 날의 어제.
    expect(
      activityDayLabel(DateTime(2026, 9, 30), today: DateTime(2026, 10, 1)),
      '어제',
    );
  });

  test('시각은 오전·오후 12시간제로 적는다', () {
    expect(activityTimeLabel(DateTime(2026, 10, 15, 0, 5)), '오전 12:05');
    expect(activityTimeLabel(DateTime(2026, 10, 15, 9, 30)), '오전 9:30');
    expect(activityTimeLabel(DateTime(2026, 10, 15, 12)), '오후 12:00');
    expect(activityTimeLabel(DateTime(2026, 10, 15, 21, 30)), '오후 9:30');
  });
}
