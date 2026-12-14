import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/holidays.dart';

void main() {
  const holidays = Holidays({'2026-10-03': '개천절', '2026-10-05': '대체공휴일'});

  test('공휴일이면 이름을, 아니면 null을 돌려주고 시각은 보지 않는다', () {
    expect(holidays.nameOf(DateTime(2026, 10, 3)), '개천절');
    expect(holidays.nameOf(DateTime(2026, 10, 5, 23, 59)), '대체공휴일');
    expect(holidays.nameOf(DateTime(2026, 10, 4)), isNull);
    expect(const Holidays().nameOf(DateTime(2026, 10, 3)), isNull);
  });

  test('빨간 날은 일요일과 공휴일이고, 토요일은 공휴일이 아니면 빨갛지 않다', () {
    // 2026-10-03은 토요일 공휴일, 10-04는 일요일, 10-05는 월요일 공휴일, 10-10은 토요일, 10-07은 수요일.
    expect(holidays.isRedDay(DateTime(2026, 10, 3)), isTrue);
    expect(holidays.isRedDay(DateTime(2026, 10, 4)), isTrue);
    expect(holidays.isRedDay(DateTime(2026, 10, 5, 23, 59)), isTrue);
    expect(holidays.isRedDay(DateTime(2026, 10, 10)), isFalse);
    expect(holidays.isRedDay(DateTime(2026, 10, 7)), isFalse);
    // 공휴일을 받지 못한 해는 일요일만 빨갛다.
    expect(const Holidays().isRedDay(DateTime(2026, 10, 4)), isTrue);
    expect(const Holidays().isRedDay(DateTime(2026, 10, 5)), isFalse);
  });

  test('여러 해의 공휴일을 하나로 합친다', () {
    final merged = Holidays.merge([
      const Holidays({'2025-12-31': '임시공휴일'}),
      const Holidays(),
      holidays,
    ]);

    expect(
      merged,
      const Holidays({
        '2025-12-31': '임시공휴일',
        '2026-10-03': '개천절',
        '2026-10-05': '대체공휴일',
      }),
    );
    expect(Holidays.merge(const []), const Holidays());
  });

  test('날짜 키는 달과 날을 두 자리로 쓴다', () {
    expect(holidayKey(DateTime(2027, 2, 9)), '2027-02-09');
  });

  test('같은 날짜·이름이면 같다', () {
    expect(
      holidays,
      const Holidays({'2026-10-05': '대체공휴일', '2026-10-03': '개천절'}),
    );
    expect(holidays, isNot(const Holidays({'2026-10-03': '개천절'})));
    expect(
      holidays,
      isNot(const Holidays({'2026-10-03': '개천절', '2026-10-05': '한글날'})),
    );
  });
}
