import '../../model/installment.dart';
import '../../model/ledger.dart';
import '../../model/year_month.dart';
import '../../repository/installments_repository.dart';

/// [ledger]의 [installment] 할부를 그만한다. 휴지통에 넣은 달을 돌려준다(되돌리기에 쓴다).
///
/// 할부 문서를 지우고 [month]와 그 뒤 달의 회차 항목을 휴지통에 넣는다. 앞의 달(이미 낸 회차)은 남는다.
/// 온라인에서만 되고, 못 하면 [InstallmentWriteException]을 던진다.
class StopInstallmentUseCase {
  const StopInstallmentUseCase(this._installments);

  final InstallmentsRepository _installments;

  Future<List<YearMonth>> call({
    required Ledger ledger,
    required Installment installment,
    required YearMonth month,
    required String uid,
  }) => _installments.stop(
    ledgerId: ledger.id,
    id: installment.id,
    months: installmentMonthsFrom(
      startMonth: installment.startMonth,
      months: installment.months,
      from: month,
      ledgerMonths: ledger.months,
    ),
    uid: uid,
  );
}
