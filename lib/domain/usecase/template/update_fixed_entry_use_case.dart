import '../../model/entry_edit.dart';
import '../../model/expense_template.dart';
import '../../model/holidays.dart';
import '../../model/ledger.dart';
import '../../model/ledger_entries.dart';
import '../../model/year_month.dart';
import '../../repository/holidays_repository.dart';
import '../../repository/templates_repository.dart';
import '../holiday/load_holidays_use_case.dart';

/// [ledger]의 [month]에 있는 고정 지출·고정 수입 [original]을 [entry]로 고친다. [template]은 고치기 전의 반복 설정이다.
/// 작성자는 [uid]다.
///
/// 입력에 문제가 있으면 쓰지 않고 그 문제를 돌려준다([fixedEntryProblemsOf]). 저장했으면 빈 집합이다.
/// 내가 바꾼 제목·분류·결제수단·누가와 새로 고른 매달 예정일([dueDay])·쉬는 날 처리([dayOff])는 다음 달부터도 바뀐다.
/// 매달 예정일과 쉬는 날 처리는 한 묶음이다(2026-12-15). 둘 다 고르지 않았거나(null) 화면을 열 때와 같은 값을 다시 골랐으면
/// 반복 설정과 그달·뒤 달 항목의 예정일을 그대로 둔다. 하나만 골랐으면 다른 하나는 화면을 열 때 값이다.
/// 금액·지급(받음) 완료·메모는 그달만 바뀌고,
/// [amountForLater]면 금액도 다음 달부터 바뀐다. 이미 만들어진 뒤 달([monthsAfter])의 지급 전·받기 전 항목도
/// 반복 설정에서 바뀐 칸만 같이 맞춘다. 새로 정하는 예정일은 그 달들의 공휴일을 읽어 가계부의 한 달의 시작일로 정한 기간
/// 안에서 정하고(쉬는 날이면 쉬는 날 처리대로 옮긴다, [dueDateIn]),
/// 이미 저장된 예정일은 다시 계산하지 않는다. 공휴일은 예정일을 새로 정할 때만 읽는다. 연결이 없어 읽지 못하면 쓰기와 같은
/// [TemplateWriteException]([TemplateWriteFailure.offline])을 던지고, 그 밖의 읽기 실패는 그 예외를 그대로 던진다.
/// 온라인에서만 되고, 못 하면 [TemplateWriteException]을 던진다.
/// 그달 항목은 [original](고치기 화면을 열 때의 값)과 견주어 내가 바꾼 칸만 쓴다. 그사이 상대가 같은 칸을 다르게
/// 바꿨으면 [choice]대로 고르고, 없으면 [EntryEditConflict]를 던진다([TemplatesRepository.update]).
/// [startDueDay]·[startDayOff]는 고치기 화면을 열 때의 매달 예정일과 쉬는 날 처리다. 그사이 상대가 바꿨는지 견주는 데
/// 쓰고, 없으면 [template]의 것으로 본다.
class UpdateFixedEntryUseCase {
  const UpdateFixedEntryUseCase(this._templates, this._holidays);

  final TemplatesRepository _templates;
  final HolidaysRepository _holidays;

  Future<Set<EntryProblem>> call({
    required Ledger ledger,
    required YearMonth month,
    required ExpenseTemplate template,
    required LedgerEntry original,
    required EntryDraft entry,
    required int? dueDay,
    required bool amountForLater,
    required String uid,
    int? startDueDay,
    DueDayOffShift? dayOff,
    DueDayOffShift? startDayOff,
    EditConflictChoice? choice,
  }) async {
    final problems = fixedEntryProblemsOf(
      entry,
      dueDay: dueDay ?? template.dueDay,
    );
    if (problems.isNotEmpty) return problems;
    final base = EntryDraft.of(original);
    final laterMonths = monthsAfter(ledger.months, month);
    // 화면을 열 때의 매달 예정일을 다시 고른 것은 바꾼 것이 아니다. 이전 규칙으로 저장된 예정일(빨간 날)을 옮기지 않게 고르지 않은 것으로 본다.
    // 저장할 때의 반복 설정과 견주면, 그사이 상대가 매달 예정일을 바꿨을 때 다시 누른 옛 날이 새로 고른 것이 돼 상대 값을 되돌린다.
    // 매달 예정일과 쉬는 날 처리는 한 묶음이라, 둘 중 하나라도 화면을 열 때와 다르면 새로 고른 것이다.
    final opened = startDueDay ?? template.dueDay;
    final openedDayOff = startDayOff ?? template.dayOff;
    final chosen = (dueDay ?? opened, dayOff ?? openedDayOff);
    final picked = chosen == (opened, openedDayOff) ? null : chosen;
    final startDay = ledger.monthStartDay;
    // 예정일을 새로 정할 때만 공휴일을 읽는다. 아니면 저장소도 예정일을 다시 계산하지 않는다.
    final holidays = picked == null
        ? const Holidays()
        : await _loadHolidays(
            dueDateYears([month, ...laterMonths], startDay: startDay),
          );
    await _templates.update(
      ledgerId: ledger.id,
      id: template.id,
      month: month,
      template: TemplateDraft.of(template),
      base: base,
      // 예정일을 새로 골랐을 때만 그달 예정일을 옮기고, 아니면 그달 항목의 예정일을 그대로 둔다.
      entry: switch (picked) {
        (final day, final off) => fixedEntryIn(
          entry,
          month,
          day,
          holidays: holidays,
          startDay: startDay,
          dayOff: off,
        ),
        null => fixedEntryDueOn(entry, base.dueOn),
      },
      laterMonths: laterMonths,
      holidays: holidays,
      uid: uid,
      dueDay: picked?.$1,
      startDueDay: opened,
      dayOff: picked?.$2,
      startDayOff: openedDayOff,
      amountForLater: amountForLater,
      choice: choice,
      startDay: startDay,
    );
    return const {};
  }

  // 연결이 없어 공휴일을 못 읽은 것은 화면이 쓰기의 오프라인과 같게 알리도록 바꾼다.
  Future<Holidays> _loadHolidays(List<int> years) async {
    try {
      return await LoadHolidaysUseCase(_holidays)(years);
    } on HolidaysReadException catch (e) {
      throw switch (e.reason) {
        HolidaysReadFailure.offline => const TemplateWriteException(
          TemplateWriteFailure.offline,
        ),
      };
    }
  }
}
