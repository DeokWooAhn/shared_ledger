import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/entries/entry_row.dart';

void main() {
  group('예정일 표기', () {
    const january = YearMonth(2027, 1);

    test('그 항목의 달 마지막 날이면 말일이다', () {
      expect(entryDueDate(DateTime(2027, 1, 31), month: january), '말일');
    });

    test('빨간 날이라 지난달 말일로 앞당겨진 예정일은 날짜로 보인다', () {
      // 1월 항목의 예정일이 12월 31일이면 1월 내역에 '말일 예정'이 아니라 '12/31 예정'이다.
      expect(entryDueDate(DateTime(2026, 12, 31), month: january), '12/31');
    });

    test('말일이 아니면 짧은 날짜다', () {
      expect(entryDueDate(DateTime(2027, 1, 25), month: january), '1/25');
    });
  });
}
