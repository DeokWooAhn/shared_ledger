import '../../repository/entries_repository.dart';
import '../../repository/holidays_repository.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/product_events_repository.dart';
import '../ledger/set_month_start_day_use_case.dart';
import 'add_month_use_case.dart';
import 'auto_settle_use_case.dart';
import 'backfill_months_use_case.dart';
import 'fill_month_from_templates_use_case.dart';
import 'plan_auto_settle_use_case.dart';
import 'plan_month_fill_use_case.dart';
import 'plan_months_backfill_use_case.dart';

/// 달 UseCase 묶음: 반복 설정으로 그달 채우기, 예정일이 된 고정 지출·고정 수입 자동 완료,
/// 달력·달 고르기에서 그달 만들기, 옛 가계부의 달 목록 처음 모으기, 가계부의 가계부 시작일 바꾸기.
/// 홈 틀과 내역 탭, 달 고르기 시트, 설정 탭이 읽는다.
///
/// 가계부 시작일 바꾸기([setMonthStartDay])는 가계부 문서를 쓰지만 그달 예정일을 같이 다시 정해서 공휴일이 필요해
/// 이 묶음에 둔다. 파일은 가계부 영역(`usecase/ledger/`)에 있다.
class MonthUseCases {
  MonthUseCases(
    EntriesRepository entries,
    LedgerRepository ledgers,
    HolidaysRepository holidays, {
    required DateTime Function() now,
    ProductEventsRepository events = const NoProductEventsRepository(),
  }) : planMonthFill = PlanMonthFillUseCase(now),
       fillMonthFromTemplates = FillMonthFromTemplatesUseCase(
         entries,
         holidays,
       ),
       planAutoSettle = PlanAutoSettleUseCase(now),
       autoSettle = AutoSettleUseCase(entries, now),
       addMonth = AddMonthUseCase(entries, holidays, now, events),
       planMonthsBackfill = PlanMonthsBackfillUseCase(now),
       backfillMonths = BackfillMonthsUseCase(entries, ledgers, now),
       setMonthStartDay = SetMonthStartDayUseCase(ledgers, holidays, now);

  final PlanMonthFillUseCase planMonthFill;
  final FillMonthFromTemplatesUseCase fillMonthFromTemplates;
  final PlanAutoSettleUseCase planAutoSettle;
  final AutoSettleUseCase autoSettle;
  final AddMonthUseCase addMonth;
  final PlanMonthsBackfillUseCase planMonthsBackfill;
  final BackfillMonthsUseCase backfillMonths;
  final SetMonthStartDayUseCase setMonthStartDay;
}
