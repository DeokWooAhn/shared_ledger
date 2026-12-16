import 'holidays.dart';
import 'ledger.dart';
import 'year_month.dart';

/// 가계부 한 달의 기간. 두 날 모두 기간에 든다(시각은 0시).
typedef LedgerPeriod = ({DateTime first, DateTime last});

/// 한 달의 시작일 [startDay]가 달력대로(1일~말일)인지. 2~[ledgerMonthStartDayMax] 밖의 값도 달력대로로 본다.
bool isCalendarStartDay(int startDay) =>
    startDay <= ledgerCalendarStartDay || startDay > ledgerMonthStartDayMax;

/// [month] 가계부의 기간. 한 달의 시작일 [startDay]로 정한다(2026-12-15).
///
/// - 달력대로(1)면 [month]의 1일~말일이다. 쉬는 날이어도 옮기지 않는다.
/// - 월급날부터(2~28)면 (M-1)월 [startDay]일 ~ M월 ([startDay]-1)일이다. 예: 25면 12월 가계부는 11/25~12/24다.
///   월급은 쉬는 날이면 그 전 영업일에 들어와서, 기간 첫날은 (M-1)월 [startDay]일을 쉬는 날([Holidays.isDayOff])이
///   아닐 때까지 하루씩 앞당긴 날이다. 마지막 날은 다음 달 기간 첫날의 전날이라, 다음 달 첫날이 앞당겨지면 그만큼 짧아진다.
///
/// [holidays]에 그 해 공휴일이 없으면 토요일·일요일만 피한다. 필요한 해는 [ledgerPeriodYears]다.
LedgerPeriod ledgerPeriodOf(
  YearMonth month,
  int startDay, {
  required Holidays holidays,
}) {
  final first = _firstDayOf(month, startDay, holidays);
  final next = _firstDayOf(month.next, startDay, holidays);
  return (first: first, last: DateTime(next.year, next.month, next.day - 1));
}

/// [date]가 든 가계부 달. 시각은 보지 않는다. 달 이름은 기간이 끝나는 달이다(11/25~12/24 = 12월).
///
/// 달력대로면 [date]의 달이고, 월급날부터면 그 달 [startDay]일(쉬는 날이면 앞당긴 날)부터는 다음 달 가계부다.
/// [holidays]에 그 해 공휴일이 없으면 토요일·일요일만 피한다. 필요한 해는 [ledgerMonthYears]다.
YearMonth ledgerMonthOf(
  DateTime date,
  int startDay, {
  required Holidays holidays,
}) {
  final day = DateTime(date.year, date.month, date.day);
  var month = YearMonth.of(day);
  if (isCalendarStartDay(startDay)) return month;
  // 그 달 기간 첫날은 늘 전달에 있어서 [day]보다 앞이다. 다음 달(다음 달 첫날이 앞당겨져 이 달로 들어오면 그다음 달)로
  // 넘어가는지만 본다.
  while (!day.isBefore(_firstDayOf(month.next, startDay, holidays))) {
    month = month.next;
  }
  return month;
}

/// [date]가 [month] 가계부의 기간([ledgerPeriodOf]) 안인지. 시각은 보지 않는다.
bool inLedgerPeriod(
  DateTime date,
  YearMonth month,
  int startDay, {
  required Holidays holidays,
}) {
  final day = DateTime(date.year, date.month, date.day);
  final (:first, :last) = ledgerPeriodOf(month, startDay, holidays: holidays);
  return !day.isBefore(first) && !day.isAfter(last);
}

/// [date]가 든 가계부 달([ledgerMonthOf])을 정하는 데 필요한 공휴일의 해. 오래된 해부터다.
///
/// 그 달의 앞뒤 달 해다. 1월이면 지난해, 12월이면 다음 해를 더한다(다음 달 첫날이 앞당겨져 이 달로 들어올 수 있다).
List<int> ledgerMonthYears(DateTime date) {
  final month = YearMonth.of(date);
  return List.unmodifiable(
    [
      ...{month.previous.year, month.year, month.next.year},
    ]..sort(),
  );
}

/// [months] 가계부의 기간([ledgerPeriodOf])과 예정일을 정하는 데 필요한 공휴일의 해. 오래된 해부터다.
///
/// 달력대로면 그 달의 해다. 월급날부터면 기간이 전달에서 시작하고 그 첫날이 다시 앞당겨질 수 있어서
/// 그 달, 전달, 전전달의 해다(월급날 기준 1월·2월 가계부는 지난해가 들어간다).
List<int> ledgerPeriodYears(Iterable<YearMonth> months, int startDay) =>
    List.unmodifiable(
      [
        ...{
          for (final month in months)
            if (isCalendarStartDay(startDay))
              month.year
            else ...[
              month.previous.previous.year,
              month.previous.year,
              month.year,
            ],
        },
      ]..sort(),
    );

// [month] 가계부의 첫날. 달력대로면 1일, 월급날부터면 전달 [startDay]일을 쉬는 날이 아닐 때까지 앞당긴 날.
DateTime _firstDayOf(YearMonth month, int startDay, Holidays holidays) {
  if (isCalendarStartDay(startDay)) return DateTime(month.year, month.month);
  final previous = month.previous;
  var date = DateTime(previous.year, previous.month, startDay);
  while (holidays.isDayOff(date)) {
    date = DateTime(date.year, date.month, date.day - 1);
  }
  return date;
}
