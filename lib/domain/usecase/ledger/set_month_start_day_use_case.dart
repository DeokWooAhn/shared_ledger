import '../../model/expense_template.dart';
import '../../model/holidays.dart';
import '../../model/ledger.dart';
import '../../model/ledger_period.dart';
import '../../model/year_month.dart';
import '../../repository/entries_repository.dart';
import '../../repository/holidays_repository.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/settings_repository.dart';
import '../holiday/load_holidays_use_case.dart';

/// [ledger]의 한 달의 시작일을 [startDay]로 바꾼다(2026-12-15). **관리자([uid])만** 할 수 있다(규칙의 ownerManages).
///
/// 범위 밖이면 쓰지 않고 그 문제를 돌려준다([monthStartDayProblemOf]). 지금 값과 같으면 가계부 문서는 쓰지 않는다.
///
/// 이미 적은 날짜는 옮기지 않는다. 새 기준으로 정한 이번 달·다음 달 가계부([ledgerMonthOf])의 지급 전·받기 전
/// 고정 지출·고정 수입 가운데 반복 설정([templates])이 있는 것만 예정일을 새 기준으로 다시 정한다([dueDateIn]).
/// 자동 완료된 적이 있는 것(`autoSettled`)과 휴지통 항목은 저장소가 건너뛴다. 이 다시 정하기는 변경 기록을 남기지 않는다.
///
/// **예정일을 먼저 다시 정하고 시작일은 마지막에 쓴다.** 상대 기기는 새 시작일을 받는 순간 새 기준의 이번 달로 옮겨
/// 자동 완료를 하는데, 그때 옛 예정일이 남아 있으면 그 날로 완료해 버리기 때문이다. 다시 정하기가 중간에 실패하면
/// 시작일은 그대로라, 다시 저장하면 그때의 이번 달·다음 달로 처음부터 다시 한다. 이미 새 예정일인 항목은 저장소가 건너뛰어
/// 여러 번 해도 결과가 같다. 다시 정하기는 지금 값과 같아도 **언제나** 한다.
///
/// 반복 설정과 공휴일은 쓰기 전에 읽는다. 공휴일을 연결이 없어 읽지 못하면 [SettingsWriteException]
/// ([SettingsWriteFailure.offline])을 던지고 아무것도 쓰지 않는다. 예정일 다시 정하기의 실패는 `EntryWriteException`,
/// 시작일 쓰기의 실패는 `SettingsWriteException`으로 그대로 던진다(앞의 것이면 시작일은 아직 그대로다).
class SetMonthStartDayUseCase {
  const SetMonthStartDayUseCase(
    this._ledgers,
    this._entries,
    this._holidays,
    this._now,
  );

  final LedgerRepository _ledgers;
  final EntriesRepository _entries;
  final HolidaysRepository _holidays;
  final DateTime Function() _now;

  Future<MonthStartDayProblem?> call({
    required Ledger ledger,
    required int startDay,
    required String uid,
    required Future<List<ExpenseTemplate>> Function() templates,
  }) async {
    final problem = monthStartDayProblemOf(startDay);
    if (problem != null) return problem;
    final all = await templates();
    final now = _now();
    final calendarMonth = YearMonth.of(now);
    // 새 기준의 이번 달은 달력의 이번 달이거나 그 뒤 달이다. 이번 달을 정하는 해와 그 뒤 두 달의 예정일을 정하는 해를 같이 읽는다.
    final holidays = all.isEmpty
        ? const Holidays()
        : await _loadHolidays({
            ...ledgerMonthYears(now),
            ...dueDateYears([
              calendarMonth,
              calendarMonth.next,
              calendarMonth.next.next,
            ], startDay: startDay),
          });
    if (all.isNotEmpty) {
      final thisMonth = ledgerMonthOf(now, startDay, holidays: holidays);
      for (final month in [thisMonth, thisMonth.next]) {
        await _entries.redateFixed(
          ledgerId: ledger.id,
          month: month,
          dueOns: {
            for (final template in all)
              (kind: template.kind, id: template.id): template.dueOn(
                month,
                holidays: holidays,
                startDay: startDay,
              ),
          },
          uid: uid,
        );
      }
    }
    if (startDay != ledger.monthStartDay) {
      await _ledgers.setMonthStartDay(
        ledgerId: ledger.id,
        startDay: startDay,
        uid: uid,
      );
    }
    return null;
  }

  // 연결이 없어 공휴일을 못 읽은 것은 화면이 설정 쓰기의 오프라인과 같게 알리도록 바꾼다.
  Future<Holidays> _loadHolidays(Iterable<int> years) async {
    try {
      return await LoadHolidaysUseCase(_holidays)(years);
    } on HolidaysReadException catch (e) {
      throw switch (e.reason) {
        HolidaysReadFailure.offline => const SettingsWriteException(
          SettingsWriteFailure.offline,
        ),
      };
    }
  }
}
