import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_period.dart';
import 'package:shared_ledger/domain/model/year_month.dart';

// 공휴일을 받지 못한 해. 토요일·일요일만 쉬는 날이다.
const noHolidays = Holidays();

// 2026-12-25(금) 성탄절.
const christmas = Holidays({'2026-12-25': '기독탄신일'});

// 9/24(목)~9/26(토) 사흘 연휴. 9/27은 일요일이라 연휴가 나흘이다.
const longWeekend = Holidays({
  '2026-09-24': '추석 연휴',
  '2026-09-25': '추석',
  '2026-09-26': '추석 연휴',
});

LedgerPeriod period(DateTime first, DateTime last) =>
    (first: first, last: last);

void main() {
  group('가계부 기간', () {
    test('달력대로(1)면 그달 1일~말일이고, 1일이 쉬는 날이어도 옮기지 않는다', () {
      // 2026-11-01은 일요일이다.
      expect(
        ledgerPeriodOf(const YearMonth(2026, 11), 1, holidays: noHolidays),
        period(DateTime(2026, 11, 1), DateTime(2026, 11, 30)),
      );
      expect(
        ledgerPeriodOf(const YearMonth(2026, 2), 1, holidays: noHolidays),
        period(DateTime(2026, 2, 1), DateTime(2026, 2, 28)),
      );
    });

    test('월급날 25일이면 12월 가계부는 11/25~12/24다', () {
      // 11/25(수)와 12/25(금)는 쉬는 날이 아니다(공휴일을 받지 못했다).
      expect(
        ledgerPeriodOf(const YearMonth(2026, 12), 25, holidays: noHolidays),
        period(DateTime(2026, 11, 25), DateTime(2026, 12, 24)),
      );
    });

    test('해를 넘는 1월 가계부는 지난해 12월에 시작하고, 시작일이 공휴일이면 그 전 영업일부터다', () {
      // 12/25(금)가 성탄절이라 1월 가계부는 12/24(목)부터다. 1/25(월)는 쉬는 날이 아니다.
      expect(
        ledgerPeriodOf(const YearMonth(2027, 1), 25, holidays: christmas),
        period(DateTime(2026, 12, 24), DateTime(2027, 1, 24)),
      );
      // 그만큼 12월 가계부는 하루 짧다.
      expect(
        ledgerPeriodOf(const YearMonth(2026, 12), 25, holidays: christmas),
        period(DateTime(2026, 11, 25), DateTime(2026, 12, 23)),
      );
    });

    test('월급날 28일이면 2월이 짧아도 기간이 이어지고, 2/28이 일요일이면 금요일부터다', () {
      // 2027-01-28(목), 2027-02-28(일)·2-27(토)이라 3월 가계부는 2/26(금)부터다.
      expect(
        ledgerPeriodOf(const YearMonth(2027, 2), 28, holidays: noHolidays),
        period(DateTime(2027, 1, 28), DateTime(2027, 2, 25)),
      );
      expect(
        ledgerPeriodOf(
          const YearMonth(2027, 3),
          28,
          holidays: noHolidays,
        ).first,
        DateTime(2027, 2, 26),
      );
    });

    test('시작일이 토요일이면 금요일, 일요일이면 토요일도 건너 금요일부터다', () {
      // 2026-10-24는 토요일, 10-25는 일요일이다.
      expect(
        ledgerPeriodOf(
          const YearMonth(2026, 11),
          24,
          holidays: noHolidays,
        ).first,
        DateTime(2026, 10, 23),
      );
      expect(
        ledgerPeriodOf(
          const YearMonth(2026, 11),
          25,
          holidays: noHolidays,
        ).first,
        DateTime(2026, 10, 23),
      );
    });

    test('긴 연휴에 걸리면 연휴 앞 영업일까지 당기고, 앞 달 기간은 그만큼 짧아진다', () {
      // 9/25가 연휴 한가운데라 9/24도 건너 9/23(수)부터다. 다음 시작일 10/25(일)는 10/23(금)으로 당긴다.
      expect(
        ledgerPeriodOf(const YearMonth(2026, 10), 25, holidays: longWeekend),
        period(DateTime(2026, 9, 23), DateTime(2026, 10, 22)),
      );
      expect(
        ledgerPeriodOf(
          const YearMonth(2026, 9),
          25,
          holidays: longWeekend,
        ).last,
        DateTime(2026, 9, 22),
      );
    });

    test('2~28 밖의 값은 달력대로로 본다', () {
      expect(isCalendarStartDay(1), isTrue);
      expect(isCalendarStartDay(0), isTrue);
      expect(isCalendarStartDay(29), isTrue);
      expect(isCalendarStartDay(2), isFalse);
      expect(isCalendarStartDay(28), isFalse);
    });
  });

  group('날짜가 든 가계부 달', () {
    test('달력대로면 그 날의 달이다', () {
      expect(
        ledgerMonthOf(DateTime(2026, 11, 25), 1, holidays: noHolidays),
        const YearMonth(2026, 11),
      );
    });

    test('월급날 25일이면 24일까지는 그달, 25일부터는 다음 달 가계부다', () {
      expect(
        ledgerMonthOf(DateTime(2026, 11, 24, 23, 59), 25, holidays: noHolidays),
        const YearMonth(2026, 11),
      );
      expect(
        ledgerMonthOf(DateTime(2026, 11, 25), 25, holidays: noHolidays),
        const YearMonth(2026, 12),
      );
      expect(
        ledgerMonthOf(DateTime(2026, 12, 24), 25, holidays: noHolidays),
        const YearMonth(2026, 12),
      );
    });

    test('다음 달 시작일이 앞당겨지면 그날부터 다음 달이고, 해를 넘는다', () {
      // 12/25가 성탄절이라 12/24부터 2027년 1월 가계부다.
      expect(
        ledgerMonthOf(DateTime(2026, 12, 23), 25, holidays: christmas),
        const YearMonth(2026, 12),
      );
      expect(
        ledgerMonthOf(DateTime(2026, 12, 24), 25, holidays: christmas),
        const YearMonth(2027, 1),
      );
      // 10/25(일)라 10/23(금)부터 11월 가계부다.
      expect(
        ledgerMonthOf(DateTime(2026, 10, 23), 25, holidays: noHolidays),
        const YearMonth(2026, 11),
      );
      expect(
        ledgerMonthOf(DateTime(2026, 10, 22), 25, holidays: noHolidays),
        const YearMonth(2026, 10),
      );
    });

    test('기간 안인지는 첫날과 마지막 날을 넣어서 본다', () {
      const december = YearMonth(2026, 12);
      expect(
        inLedgerPeriod(
          DateTime(2026, 11, 25),
          december,
          25,
          holidays: christmas,
        ),
        isTrue,
      );
      expect(
        inLedgerPeriod(
          DateTime(2026, 12, 23),
          december,
          25,
          holidays: christmas,
        ),
        isTrue,
      );
      expect(
        inLedgerPeriod(
          DateTime(2026, 12, 24),
          december,
          25,
          holidays: christmas,
        ),
        isFalse,
      );
      expect(
        inLedgerPeriod(
          DateTime(2026, 11, 24),
          december,
          25,
          holidays: christmas,
        ),
        isFalse,
      );
    });
  });

  group('읽을 공휴일의 해', () {
    test('오늘이 든 달을 정하려면 앞뒤 달의 해를 읽는다', () {
      expect(ledgerMonthYears(DateTime(2026, 6, 10)), [2026]);
      expect(ledgerMonthYears(DateTime(2026, 12, 24)), [2026, 2027]);
      expect(ledgerMonthYears(DateTime(2027, 1, 3)), [2026, 2027]);
    });

    test('기간은 달력대로면 그해, 월급날부터면 전달·전전달의 해도 읽는다', () {
      expect(ledgerPeriodYears([const YearMonth(2027, 1)], 1), [2027]);
      expect(ledgerPeriodYears([const YearMonth(2027, 1)], 25), [2026, 2027]);
      expect(ledgerPeriodYears([const YearMonth(2027, 2)], 25), [2026, 2027]);
      expect(ledgerPeriodYears([const YearMonth(2027, 3)], 25), [2027]);
    });
  });

  group('한 달의 시작일 검사와 권한', () {
    test('1~28만 받는다', () {
      expect(monthStartDayProblemOf(1), isNull);
      expect(monthStartDayProblemOf(28), isNull);
      expect(monthStartDayProblemOf(0), MonthStartDayProblem.outOfRange);
      expect(monthStartDayProblemOf(29), MonthStartDayProblem.outOfRange);
    });

    test('한 달 나누기는 관리자만 바꾼다', () {
      const ledger = Ledger(
        id: 'l1',
        name: '우리 가계부',
        ownerUid: 'owner',
        roles: {'editor': MemberRole.editor, 'viewer': MemberRole.viewer},
      );
      expect(ledger.monthStartDay, ledgerCalendarStartDay);
      expect(ledger.canChangeMonthStartDay('owner'), isTrue);
      expect(ledger.canChangeMonthStartDay('editor'), isFalse);
      expect(ledger.canChangeMonthStartDay('viewer'), isFalse);
      expect(ledger.canChangeMonthStartDay('stranger'), isFalse);
    });
  });
}
