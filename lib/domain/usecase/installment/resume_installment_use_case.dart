import '../../model/installment.dart';
import '../../model/year_month.dart';
import '../../repository/installments_repository.dart';

/// 그만한 할부 [installment]를 되살린다(되돌리기). [months]는 그만하며 휴지통에 넣은 달이다.
class ResumeInstallmentUseCase {
  const ResumeInstallmentUseCase(this._installments);

  final InstallmentsRepository _installments;

  Future<void> call({
    required String ledgerId,
    required Installment installment,
    required List<YearMonth> months,
    required String uid,
  }) => _installments.resume(
    ledgerId: ledgerId,
    installment: installment,
    months: months,
    uid: uid,
  );
}
