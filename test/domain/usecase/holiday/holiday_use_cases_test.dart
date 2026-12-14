import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/usecase/holiday/holiday_use_cases.dart';

import '../../../../testing/fakes.dart';

void main() {
  test('그해 공휴일을 지켜보고, 받아 둔 것이 없으면 빈 해다', () async {
    final holidays = FakeHolidaysRepository({
      2026: const Holidays({'2026-10-03': '개천절'}),
    });
    final useCases = HolidayUseCases(holidays);

    expect(
      (await useCases.watchHolidays(2026).first).nameOf(DateTime(2026, 10, 3)),
      '개천절',
    );
    expect(await useCases.watchHolidays(2027).first, const Holidays());
    expect(holidays.watched, [2026, 2027]);
  });

  test('예정일을 정할 공휴일은 여러 해를 서버에서 한 번씩 읽어 합친다', () async {
    final holidays = FakeHolidaysRepository({
      2025: const Holidays({'2025-12-31': '임시공휴일'}),
      2026: const Holidays({'2026-01-01': '신정'}),
    });
    final useCases = HolidayUseCases(holidays);

    expect(
      await useCases.loadHolidays([2025, 2026, 2027]),
      const Holidays({'2025-12-31': '임시공휴일', '2026-01-01': '신정'}),
    );
    expect(holidays.loaded, [2025, 2026, 2027]);
    expect(holidays.watched, isEmpty);
  });

  test('기기에 받아 둔 공휴일과 서버 값이 다르면 서버 값을 쓴다', () async {
    // 기기 캐시에는 나중에 정해진 임시공휴일이 빠져 있다.
    final holidays = FakeHolidaysRepository(
      {
        2026: const Holidays({'2026-10-03': '개천절'}),
      },
      {
        2026: const Holidays({'2026-10-03': '개천절', '2026-10-02': '임시공휴일'}),
      },
    );

    expect(
      await HolidayUseCases(holidays).loadHolidays([2026]),
      const Holidays({'2026-10-03': '개천절', '2026-10-02': '임시공휴일'}),
    );
    expect(holidays.watched, isEmpty);
  });

  test('공휴일을 읽지 못하면 그 실패를 그대로 던진다', () async {
    final useCases = HolidayUseCases(FakeHolidaysRepository()..failing = true);

    await expectLater(
      useCases.loadHolidays([2026]),
      throwsA(isA<FakeFailure>()),
    );
  });
}
