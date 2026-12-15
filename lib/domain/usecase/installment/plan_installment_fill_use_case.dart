import '../../model/expense_template.dart';
import '../../model/holidays.dart';
import '../../model/installment.dart';
import '../../model/ledger.dart';
import '../../model/ledger_period.dart';
import '../../model/month_ledger.dart';
import '../../model/year_month.dart';

/// 보고 있는 달에 할부 회차로 채울 것.
class InstallmentFill {
  InstallmentFill({
    required this.ledgerId,
    required this.month,
    required List<Installment> installments,
    this.recordMonth = false,
  }) : installments = List.unmodifiable(installments);

  final String ledgerId;
  final YearMonth month;

  /// 그달에 회차 항목이 아직 없는 할부. 밖에서 고칠 수 없다(고정 지출 채우기의 `PlannedFill.templates`와 같다).
  ///
  /// 이 값은 공급자가 내놓고 `==`로 견줘서, 밖에서 고치면 요청과 [hashCode]가 같이 바뀐다.
  final List<Installment> installments;

  /// 채우면서 가계부의 항목 있는 달 목록에 그달을 더할지([Ledger.needsToRecord]).
  final bool recordMonth;

  @override
  bool operator ==(Object other) =>
      other is InstallmentFill &&
      other.ledgerId == ledgerId &&
      other.month == month &&
      _same(other.installments, installments) &&
      other.recordMonth == recordMonth;

  @override
  int get hashCode =>
      Object.hash(ledgerId, month, Object.hashAll(installments), recordMonth);

  static bool _same(List<Installment> a, List<Installment> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 보고 있는 [month]에 할부 회차로 채울 것을 정한다. 채울 것이 없거나 채울 수 없으면 null.
///
/// 거르는 조건은 고정 지출 채우기([PlanMonthFillUseCase])와 같다: 보기 전용이면, 자동으로 채우지 않는 달이면
/// ([fillsFromTemplates]), 홈·내역 탭이 오가지 않는 달이면, 그달 항목이나 할부를 아직 받지 못했으면 null이다.
///
/// 그달 항목([entries])과 할부([installments])는 앞의 조건을 지난 뒤에만 꺼낸다. 공급자가 그때만 구독하게 하려는 것이다.
/// 이번 달은 오늘이 든 가계부 달이다([ledgerMonthOf]). 월급날 기준이면 [holidays]를 보고 정한다.
class PlanInstallmentFillUseCase {
  const PlanInstallmentFillUseCase(this._now);

  final DateTime Function() _now;

  InstallmentFill? call({
    required Ledger? ledger,
    required bool canWrite,
    required YearMonth month,
    required List<YearMonth>? ledgerMonths,
    required MonthLedger? Function() entries,
    required List<Installment>? Function() installments,
    Holidays holidays = const Holidays(),
  }) {
    if (!canWrite || ledger == null) return null;
    final thisMonth = ledgerMonthOf(
      _now(),
      ledger.monthStartDay,
      holidays: holidays,
    );
    if (!fillsFromTemplates(month, thisMonth: thisMonth)) return null;
    // 보기만 해서 그달이 생기지 않게 한다. 목록을 아직 모으지 않은 가계부(null)는 예전처럼 채운다.
    if (ledgerMonths != null && !ledgerMonths.contains(month)) return null;
    // 둘 다 꺼내야 둘 다 구독한다.
    final (got, all) = (entries(), installments());
    if (got == null || all == null) return null;
    final missing = installmentsMissingIn(month, all, got.extraIds);
    if (missing.isEmpty) return null;
    return InstallmentFill(
      ledgerId: ledger.id,
      month: month,
      installments: missing,
      recordMonth: ledger.needsToRecord(month),
    );
  }
}
