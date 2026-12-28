import '../../model/installment.dart';
import '../../model/ledger.dart';
import '../../model/ledger_entries.dart';
import '../../model/product_event.dart';
import '../../model/year_month.dart';
import '../../repository/installments_repository.dart';
import '../../repository/product_events_repository.dart';

/// [ledger]의 [month]에 신용카드 할부를 더한다. 1회차가 [month]에 들어간다. 작성자는 [uid]다.
///
/// 입력에 문제가 있으면 쓰지 않고 그 문제를 돌려준다([installmentEntryProblemsOf]). 저장했으면 둘 다 빈 집합이다.
/// 할부 문서와 회차 항목(1회차 달과 가계부에 이미 있는 뒤 달)을 한 트랜잭션으로 만들고,
/// 그달에 처음 넣는 항목이면 가계부의 항목 있는 달 목록에 그달을 같이 더한다([Ledger.needsToRecord]).
/// 온라인에서만 되고, 못 하면 [InstallmentWriteException]을 던진다.
class AddInstallmentUseCase {
  const AddInstallmentUseCase(this._installments, this._events);

  final InstallmentsRepository _installments;
  final ProductEventsRepository _events;

  Future<InstallmentProblems> call({
    required Ledger ledger,
    required YearMonth month,
    required EntryDraft entry,
    required int? months,
    required int fee,
    required int freeMonths,
    required bool paidByCard,
    required String uid,
  }) async {
    final problems = installmentEntryProblemsOf(
      entry,
      months: months,
      fee: fee,
      freeMonths: freeMonths,
      paidByCard: paidByCard,
    );
    if (problems.entry.isNotEmpty ||
        problems.installment.isNotEmpty ||
        months == null) {
      return problems;
    }
    final draft = installmentDraftFor(
      entry,
      startMonth: month,
      months: months,
      fee: fee,
      freeMonths: freeMonths,
    );
    await _installments.add(
      ledgerId: ledger.id,
      draft: draft,
      months: installmentMonthsFrom(
        startMonth: month,
        months: months,
        from: month,
        ledgerMonths: ledger.months,
      ),
      uid: uid,
      recordMonth: ledger.needsToRecord(month),
    );
    _events.log(const InstallmentAdded());
    return problems;
  }
}
