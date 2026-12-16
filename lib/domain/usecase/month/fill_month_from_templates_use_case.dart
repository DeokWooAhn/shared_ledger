import '../../model/expense_template.dart';
import '../../model/holidays.dart';
import '../../repository/entries_repository.dart';
import '../../repository/holidays_repository.dart';
import '../holiday/load_holidays_use_case.dart';
import 'plan_month_fill_use_case.dart';

/// [fill]의 반복 설정으로 그달 고정 지출·고정 수입(지급 전·받기 전)을 만들고 만든 개수를 돌려준다. 작성자는 [uid]다.
///
/// 그달 예정일은 공휴일을 읽어 가계부의 한 달의 시작일([PlannedFill.startDay])로 정한 기간 안에서 정한다
/// (쉬는 날이면 반복 설정대로 옮긴다, [dueDateIn]). 공휴일을 연결이 없어 읽지 못하면 쓰기와 같은
/// [EntryWriteException]([EntryWriteFailure.offline])을 던지고, 그 밖의 읽기 실패는 그 예외를 그대로 던진다.
/// 이미 있는 것(휴지통 포함)은 저장소가 건너뛴다. 온라인에서만 되고, 연결이 없으면 [EntryWriteException]을 던진다.
///
/// 그사이 관리자가 시작일을 바꿨으면 저장소가 쓰지 않고 [MonthStartDayChangedException]을 던지고, 여기서도 **다시 채우지 않고**
/// 그대로 던진다. 채우기 요청은 화면이 가계부를 지켜보며 만들어서, 새 시작일로 그달을 채울지부터 다시 정해야 한다
/// (`MonthFillNotifier`). 여기서 새 시작일로 다시 채우면 새 기준으로는 지난 달이 된 달에도 만들 수 있다.
class FillMonthFromTemplatesUseCase {
  const FillMonthFromTemplatesUseCase(this._entries, this._holidays);

  final EntriesRepository _entries;
  final HolidaysRepository _holidays;

  Future<int> call(PlannedFill fill, {required String uid}) async {
    final Holidays holidays;
    try {
      holidays = await LoadHolidaysUseCase(_holidays)(
        dueDateYears([fill.month], startDay: fill.startDay),
      );
    } on HolidaysReadException catch (e) {
      // 연결이 없어 공휴일을 못 읽은 것은 화면이 쓰기의 오프라인과 같게 알리도록 바꾼다.
      throw switch (e.reason) {
        HolidaysReadFailure.offline => const EntryWriteException(
          EntryWriteFailure.offline,
        ),
      };
    }
    return _entries.fillPlanned(
      ledgerId: fill.ledgerId,
      month: fill.month,
      templates: fill.templates,
      holidays: holidays,
      uid: uid,
      recordMonth: fill.recordMonth,
      startDay: fill.startDay,
    );
  }
}
