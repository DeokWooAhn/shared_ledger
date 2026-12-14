import '../../repository/entries_repository.dart';
import '../../repository/holidays_repository.dart';
import '../../repository/ledger_repository.dart';
import 'add_month_use_case.dart';
import 'auto_settle_use_case.dart';
import 'backfill_months_use_case.dart';
import 'fill_month_from_templates_use_case.dart';
import 'plan_auto_settle_use_case.dart';
import 'plan_month_fill_use_case.dart';
import 'plan_months_backfill_use_case.dart';

/// 달 UseCase 묶음: 반복 설정으로 그달 채우기, 예정일이 된 고정 지출·고정 수입 자동 완료,
/// 달력·달 고르기에서 그달 만들기, 옛 가계부의 달 목록 처음 모으기.
/// 홈 틀과 내역 탭, 달 고르기 시트가 읽는다.
class MonthUseCases {
  MonthUseCases(
    EntriesRepository entries,
    LedgerRepository ledgers,
    HolidaysRepository holidays, {
    required DateTime Function() now,
  }) : planMonthFill = PlanMonthFillUseCase(now),
       fillMonthFromTemplates = FillMonthFromTemplatesUseCase(
         entries,
         holidays,
       ),
       planAutoSettle = PlanAutoSettleUseCase(now),
       autoSettle = AutoSettleUseCase(entries, now),
       addMonth = AddMonthUseCase(entries, holidays, now),
       planMonthsBackfill = PlanMonthsBackfillUseCase(now),
       backfillMonths = BackfillMonthsUseCase(entries, ledgers, now);

  final PlanMonthFillUseCase planMonthFill;
  final FillMonthFromTemplatesUseCase fillMonthFromTemplates;
  final PlanAutoSettleUseCase planAutoSettle;
  final AutoSettleUseCase autoSettle;
  final AddMonthUseCase addMonth;
  final PlanMonthsBackfillUseCase planMonthsBackfill;
  final BackfillMonthsUseCase backfillMonths;
}
