import '../../model/expense_template.dart';
import '../../model/holidays.dart';
import '../../model/ledger_period.dart';
import '../../model/product_event.dart';
import '../../model/year_month.dart';
import '../../repository/entries_repository.dart';
import '../../repository/holidays_repository.dart';
import '../../repository/product_events_repository.dart';
import '../holiday/load_holidays_use_case.dart';

/// 달력에서 [month] 가계부를 새로 만든다. 그달을 항목 있는 달 목록에 더하고, 반복 설정이 있으면 그달 고정 지출·고정 수입(지급 전·받기 전)으로 채운다.
///
/// 지난 달은 채우지 않고 달만 만든다([fillsTemplatesOnAdd]). 이번 달은 오늘이 든 가계부 달이다([ledgerMonthOf],
/// 가계부의 한 달의 시작일 [startDay]로 정한다). 반복 설정([templates])은 채울 때만 읽는다. 공휴일은 달력대로면 채울 반복 설정이
/// 있을 때만, 월급날 기준이면 이번 달을 정하는 데도 필요해서 늘 읽는다.
/// 그달 예정일은 공휴일을 보고 기간 안에서 정한다(쉬는 날이면 반복 설정대로 옮긴다, [dueDateIn]). 공휴일을 연결이 없어 읽지 못하면 쓰기와 같은
/// [EntryWriteException]([EntryWriteFailure.offline])을 던지고, 그 밖의 읽기 실패는 그 예외를 그대로 던진다.
/// 한 트랜잭션이라 온라인에서만 되고, 연결이 없으면 [EntryWriteException]을 던진다.
///
/// 그사이 관리자가 시작일을 바꿨으면 저장소가 쓰지 않고 [MonthStartDayChangedException]으로 알린다. 그러면 그 시작일로
/// 이번 달·채울지·공휴일을 다시 정해 **한 번만** 다시 한다. 다시 할 때도 또 바뀌었으면 그 예외를 그대로 던진다.
class AddMonthUseCase {
  const AddMonthUseCase(this._entries, this._holidays, this._now, this._events);

  final EntriesRepository _entries;
  final HolidaysRepository _holidays;
  final DateTime Function() _now;
  final ProductEventsRepository _events;

  Future<void> call({
    required String ledgerId,
    required YearMonth month,
    required String uid,
    required Future<List<ExpenseTemplate>> Function() templates,
    required int startDay,
  }) async {
    try {
      await _add(
        ledgerId: ledgerId,
        month: month,
        uid: uid,
        templates: templates,
        startDay: startDay,
      );
    } on MonthStartDayChangedException catch (e) {
      await _add(
        ledgerId: ledgerId,
        month: month,
        uid: uid,
        templates: templates,
        startDay: e.startDay,
      );
    }
  }

  Future<void> _add({
    required String ledgerId,
    required YearMonth month,
    required String uid,
    required Future<List<ExpenseTemplate>> Function() templates,
    required int startDay,
  }) async {
    final now = _now();
    final calendar = isCalendarStartDay(startDay);
    // 월급날 기준은 이번 달을 정하는 데도 공휴일이 필요해서, 그달 예정일에 필요한 해와 함께 먼저 읽는다.
    var holidays = calendar
        ? const Holidays()
        : await _loadHolidays({
            ...ledgerMonthYears(now),
            ...dueDateYears([month], startDay: startDay),
          });
    final thisMonth = ledgerMonthOf(now, startDay, holidays: holidays);
    final fills = fillsTemplatesOnAdd(month, thisMonth: thisMonth);
    final toFill = fills ? await templates() : const <ExpenseTemplate>[];
    // 달력대로면 예정일을 정할 반복 설정이 있을 때만 공휴일을 읽는다.
    if (calendar && toFill.isNotEmpty) {
      holidays = await _loadHolidays(dueDateYears([month]));
    }
    await _entries.fillPlanned(
      ledgerId: ledgerId,
      month: month,
      templates: toFill,
      holidays: holidays,
      uid: uid,
      recordMonth: true,
      startDay: startDay,
    );
    _events.log(const MonthAdded());
  }

  // 연결이 없어 공휴일을 못 읽은 것은 화면이 쓰기의 오프라인과 같게 알리도록 바꾼다.
  Future<Holidays> _loadHolidays(Iterable<int> years) async {
    try {
      return await LoadHolidaysUseCase(_holidays)(years);
    } on HolidaysReadException catch (e) {
      throw switch (e.reason) {
        HolidaysReadFailure.offline => const EntryWriteException(
          EntryWriteFailure.offline,
        ),
      };
    }
  }
}
