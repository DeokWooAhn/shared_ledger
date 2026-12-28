import '../../model/expense_template.dart';
import '../../model/holidays.dart';
import '../../model/ledger.dart';
import '../../model/ledger_entries.dart';
import '../../model/product_event.dart';
import '../../model/year_month.dart';
import '../../repository/holidays_repository.dart';
import '../../repository/product_events_repository.dart';
import '../../repository/templates_repository.dart';
import '../holiday/load_holidays_use_case.dart';

/// [ledger]의 [month]에 고정 지출·고정 수입 [entry]를 더한다. 매달 예정일은 [dueDay], 쉬는 날 처리는 [dayOff]다. 작성자는 [uid]다.
///
/// 입력에 문제가 있으면 쓰지 않고 그 문제를 돌려준다([fixedEntryProblemsOf]). 저장했으면 빈 집합이다.
/// 반복 설정과 그달 항목을 같은 id로 만들고, 이미 만들어진 뒤 달([monthsAfter])에도 그달 항목(지급 전·받기 전)을 만든다.
/// 예정일은 그 달들의 공휴일을 읽어 가계부의 한 달의 시작일([Ledger.monthStartDay])로 정한 기간 안에서 정한다
/// (쉬는 날이면 [dayOff]대로 옮긴다, [dueDateIn]). 공휴일을 연결이 없어 읽지 못하면 쓰기와 같은
/// [TemplateWriteException]([TemplateWriteFailure.offline])을 던지고, 그 밖의 읽기 실패는 그 예외를 그대로 던진다.
/// 그달에 처음 넣는 항목이면 가계부의 항목 있는 달 목록에 그달을 같이 더한다([Ledger.needsToRecord]).
/// 온라인에서만 되고, 못 하면 [TemplateWriteException]을 던진다.
class AddFixedEntryUseCase {
  const AddFixedEntryUseCase(this._templates, this._holidays, this._events);

  final TemplatesRepository _templates;
  final HolidaysRepository _holidays;
  final ProductEventsRepository _events;

  Future<Set<EntryProblem>> call({
    required Ledger ledger,
    required YearMonth month,
    required EntryDraft entry,
    required int? dueDay,
    required String uid,
    DueDayOffShift dayOff = DueDayOffShift.before,
  }) async {
    final problems = fixedEntryProblemsOf(entry, dueDay: dueDay);
    if (problems.isNotEmpty || dueDay == null) return problems;
    final laterMonths = monthsAfter(ledger.months, month);
    final startDay = ledger.monthStartDay;
    final Holidays holidays;
    try {
      holidays = await LoadHolidaysUseCase(_holidays)(
        dueDateYears([month, ...laterMonths], startDay: startDay),
      );
    } on HolidaysReadException catch (e) {
      // 연결이 없어 공휴일을 못 읽은 것은 화면이 쓰기의 오프라인과 같게 알리도록 바꾼다.
      throw switch (e.reason) {
        HolidaysReadFailure.offline => const TemplateWriteException(
          TemplateWriteFailure.offline,
        ),
      };
    }
    await _templates.add(
      ledgerId: ledger.id,
      month: month,
      draft: templateDraftOf(
        entry,
        dueDay: dueDay,
        amount: entry.amount,
        dayOff: dayOff,
      ),
      entry: fixedEntryIn(
        entry,
        month,
        dueDay,
        holidays: holidays,
        startDay: startDay,
        dayOff: dayOff,
      ),
      laterMonths: laterMonths,
      holidays: holidays,
      uid: uid,
      recordMonth: ledger.needsToRecord(month),
      startDay: startDay,
    );
    _events.log(EntryAdded(entry.kind));
    return const {};
  }
}
