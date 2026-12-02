import '../../model/installment.dart';
import '../../model/ledger.dart';
import '../../model/year_month.dart';
import '../../repository/installments_repository.dart';

/// [ledger]의 [installment] 할부를 그만한다. 휴지통에 넣은 달을 돌려준다(되돌리기에 쓴다).
///
/// 할부 문서를 지우고 [month]부터 마지막 회차까지의 항목을 휴지통에 넣는다. 앞의 달(이미 낸 회차)은 남는다.
/// 가계부의 달 목록에 없는 달에도 회차가 있을 수 있어서 남은 회차의 달을 모두 넘긴다([installmentMonthsLeft]).
/// 항목이 없거나 이미 휴지통에 있는 달은 저장소가 건너뛴다.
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
    months: installmentMonthsLeft(
      startMonth: installment.startMonth,
      months: installment.months,
      from: month,
    ),
    uid: uid,
  );
}
